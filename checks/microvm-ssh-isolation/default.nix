{pkgs, lib, inputs, ...}: let
  dnsImage = pkgs.dockerTools.buildImage {
    name = "microvm-dns-test";
    tag = "local";
    copyToRoot = pkgs.buildEnv {
      name = "microvm-dns-test-root";
      paths = [pkgs.busybox];
      pathsToLink = ["/bin"];
    };
    config.Cmd = ["/bin/sleep" "infinity"];
  };
  testBackend = backend: let
    useNftables = backend == "nftables";
    guard = if useNftables then "nftables.service" else "microvm-ssh-isolation.service";
  in pkgs.testers.nixosTest {
  name = "microvm-ssh-isolation-${backend}";

  nodes.host = {lib, config, ...}: {
    imports = [inputs.self.nixosModules."security/microvm-ssh-isolation"];
    # Only interface metadata is needed: veth access ports emulate TAP ingress
    # without building a nested fleet. Exercise all three upstream resolvers,
    # including a declared guest which is not automatically started.
    options.microvm.vms = lib.mkOption { type = lib.types.attrs; default = {}; };
    config = let
      guest = id: {microvm.interfaces = [{type = "tap"; inherit id;}];};
    in {
      # Before 23.11 NixOS defaults flushRuleset to true. The isolation module
      # must override that default so reloads retain Docker's dynamic rules.
      system.stateVersion = "23.05";
      assertions = [
        { assertion = config.networking.firewall.backend == backend;
          message = "Isolation must preserve the original ${backend} firewall backend."; }
        { assertion = config.networking.nftables.enable == useNftables;
          message = "The independent guard must not enable NixOS nftables."; }
      ];
      environment.etc."firewall-backend".text = config.networking.firewall.backend;
      virtualisation.memorySize = 1536;
      virtualisation.diskSize = 2048;
      virtualisation.docker = {
        enable = true;
        storageDriver = "overlay2";
      };
      boot.kernelModules = ["br_netfilter"];
      boot.kernel.sysctl = {
        "net.ipv4.ip_forward" = 1;
        "net.ipv6.conf.all.forwarding" = 1;
        "net.bridge.bridge-nf-call-iptables" = 1;
        "net.bridge.bridge-nf-call-ip6tables" = 1;
      };
      microvm.vms = {
        vm-vault.flake.nixosConfigurations.vm-vault.config = guest "tap-vault";
        vm-other = {autostart = false; evaluatedConfig.config = guest "tap-other";};
        vm-third.config.config = guest "tap-third";
      };
      fmf.security.microvm-ssh-isolation = {
        enable = true;
        dockerBridgeInterfaces = ["br-test"];
        sshPorts = [22 2222];
        exceptions = [
          {vm = "vm-vault"; destination = "192.168.50.1"; reason = "Vault recovery";}
          # A CIDR prefix: covers the peer (.6), not the other guest (.4).
          {vm = "vm-vault"; destination = "192.168.50.6/31"; reason = "Prefix exception";}
        ];
      };
      # Exercise composition with the effective NixOS nft firewall as well as
      # a separately managed inet table (the router uses that arrangement).
      networking.firewall = {
        enable = true;
        allowedTCPPorts = [22 2222 8080];
      };
      networking.nftables.enable = lib.mkIf useNftables true;
      networking.nftables.tables = lib.mkIf useNftables { existing_router = {
        family = "inet";
        content = "chain input { type filter hook input priority 0; policy accept; }";
      }; };
      environment.systemPackages = [pkgs.nftables pkgs.iptables pkgs.socat pkgs.iproute2 pkgs.dnsmasq (pkgs.python3.withPackages (p: [p.scapy]))];
      systemd.services."microvm@vm-other".serviceConfig = {
        Type = "oneshot";
        ExecStart = "${pkgs.coreutils}/bin/true";
      };
    };
  };

  testScript = ''
    import json

    host.start()
    guard = "${guard}"
    host.wait_for_unit(guard)
    def check_backend():
        assert host.succeed("cat /etc/firewall-backend").strip() == "${backend}"
        if "${backend}" == "nftables":
            host.succeed("nft list table inet nixos-fw")
        else:
            host.succeed("iptables -S nixos-fw")
            host.fail("systemctl is-active nftables.service")
    check_backend()
    ${lib.optionalString (!useNftables) ''host.succeed("nft 'add table inet existing_router; add chain inet existing_router input { type filter hook input priority 0; policy accept; }'")''}
    host.succeed("nft list table inet existing_router")
    host.succeed("ip link add br-test type bridge; ip link set br-test up")
    host.succeed("ip addr add 192.168.50.1/24 dev br-test; ip addr add 192.168.50.2/24 dev br-test; ip -6 addr add fd08::1/64 dev br-test")
    # The uplink is deliberately not declared as a VM TAP: it represents the
    # remote bridge/Vault peer reached over a physical host's LAN uplink.
    for name, number in [("vault", 3), ("other", 4), ("third", 5), ("peer", 6)]:
        interface = "uplink-peer" if name == "peer" else f"tap-{name}"
        host.succeed(f"ip netns add {name}; ip link add {interface} type veth peer name eth0 netns {name}")
        host.succeed(f"ip link set {interface} master br-test; ip link set {interface} up")
        host.succeed(f"ip -n {name} link set lo up; ip -n {name} link set eth0 up")
        host.succeed(f"ip -n {name} addr add 192.168.50.{number}/24 dev eth0; ip -n {name} -6 addr add fd08::{number}/64 dev eth0 nodad")
    # This guest deliberately has no default route: replies to Docker's
    # 172.17/16 source require the host's masquerade rule to remain installed.
    assert not host.succeed("ip -n other route show default").strip()
    host.succeed("ip netns exec other dnsmasq --interface=eth0 --bind-interfaces --no-resolv --no-hosts --local=/gitlab.test/ --address=/gitlab.test/192.0.2.10 --user=root --pid-file=/run/test-dnsmasq.pid --log-facility=/run/test-dnsmasq.log")
    host.wait_for_unit("docker.service")
    host.succeed("docker load < ${dnsImage}")
    host.succeed("docker run -d --restart=always --name dns-client --network bridge --dns 192.168.50.4 microvm-dns-test:local")
    for port in [22, 8200]:
        host.succeed(f"ip netns exec peer socat TCP4-LISTEN:{port},reuseaddr,fork EXEC:cat >/dev/null 2>&1 &")
        host.succeed(f"ip netns exec peer socat TCP6-LISTEN:{port},ipv6only=1,reuseaddr,fork EXEC:cat >/dev/null 2>&1 &")
    host.wait_until_succeeds("ip netns exec peer ss -lnt | grep ':8200 '")
    host.succeed("socat TCP4-LISTEN:22,bind=192.168.50.1,reuseaddr,fork EXEC:cat >/dev/null 2>&1 &")
    host.succeed("socat TCP6-LISTEN:22,ipv6only=1,reuseaddr,fork EXEC:cat >/dev/null 2>&1 &")
    host.succeed("socat TCP4-LISTEN:2222,reuseaddr,fork EXEC:cat >/dev/null 2>&1 &")
    host.succeed("socat TCP4-LISTEN:8080,reuseaddr,fork EXEC:cat >/dev/null 2>&1 &")
    host.succeed("socat TCP6-LISTEN:8080,ipv6only=1,reuseaddr,fork EXEC:cat >/dev/null 2>&1 &")
    host.succeed("ip netns exec other socat TCP4-LISTEN:22,reuseaddr,fork EXEC:cat >/dev/null 2>&1 &")
    host.succeed("ip netns exec other socat TCP6-LISTEN:22,ipv6only=1,reuseaddr,fork EXEC:cat >/dev/null 2>&1 &")
    host.wait_until_succeeds("ss -lnt | grep ':8080 '")

    def connect(ns, address, port, allowed, source=None):
        family = "AF_INET6" if ":" in address else "AF_INET"
        program = f"import socket; s=socket.socket(socket.{family}); s.settimeout(2); "
        if source:
            program += f"s.bind(({source!r}, 0)); "
        program += f"s.connect(({address!r}, {port})); s.sendall(b'works'); assert s.recv(5) == b'works'"
        command = (f"ip netns exec {ns} " if ns else "") + "python -c " + __import__("shlex").quote(program)
        (host.succeed if allowed else host.fail)(command)

    # Docker's default bridge is IPv4-only in this fixture. Explicitly simulate
    # its IPv6 FORWARD -> DOCKER-USER path and DROP policy; IPv4 uses real Docker.
    # Forwarding is already enabled at boot, so recent Docker need not change
    # the IPv4 policy itself. Reproduce the live host's DROP policy explicitly.
    host.succeed("iptables -P FORWARD DROP")
    host.succeed("ip6tables -I FORWARD 1 -j DOCKER-USER; ip6tables -P FORWARD DROP")

    def bridge_rules(foreign=False):
        for family in ["iptables", "ip6tables"]:
            forward = host.succeed(f"{family} -S FORWARD").splitlines()
            assert forward[0] == "-P FORWARD DROP", forward
            host.succeed(f"{family} -C FORWARD -j DOCKER-USER")
            rules = host.succeed(f"{family} -S DOCKER-USER").splitlines()
            jumps = [rule for rule in rules if "-j FMF-MICROVM-BRIDGES" in rule]
            assert jumps == ["-A DOCKER-USER -j FMF-MICROVM-BRIDGES"], rules
            assert rules[1] == jumps[0], rules
            # Exact chain contents prove other ingress/egress interfaces are
            # not accepted, and stale bridge exceptions cannot survive refresh.
            assert host.succeed(f"{family} -S FMF-MICROVM-BRIDGES").splitlines() == [
                "-N FMF-MICROVM-BRIDGES",
                "-A FMF-MICROVM-BRIDGES -i br-test -o br-test -j ACCEPT",
            ]
            if foreign:
                host.succeed(f"{family} -C DOCKER-USER -j FOREIGN-TEST")
                host.succeed(f"{family} -C FOREIGN-TEST -m comment --comment foreign-marker -j RETURN")
        for key in ["iptables", "ip6tables"]:
            assert host.succeed(f"sysctl -n net.bridge.bridge-nf-call-{key}").strip() == "1"

    def peer_connectivity():
        for address in ["192.168.50.6", "fd08::6"]:
            connect(None, address, 8200, True)
            connect("third", address, 8200, True)
            connect("third", address, 22, False)
            connect(None, address, 22, True)

    with subtest("Docker FORWARD DROP reproduces guest-to-remote-Vault failure"):
        bridge_rules()
        host.succeed("iptables -D DOCKER-USER -j FMF-MICROVM-BRIDGES")
        connect(None, "192.168.50.6", 8200, True)
        connect("third", "192.168.50.6", 8200, False)
        # Seed duplicate owned jumps, stale owned bridge rules, and foreign
        # rules. Docker postStart must repair only its own state on restart.
        for family in ["iptables", "ip6tables"]:
            host.succeed(f"{family} -N FOREIGN-TEST")
            host.succeed(f"{family} -A FOREIGN-TEST -m comment --comment foreign-marker -j RETURN")
            host.succeed(f"{family} -I DOCKER-USER 1 -j FOREIGN-TEST")
            host.succeed(f"{family} -A DOCKER-USER -j FMF-MICROVM-BRIDGES")
            host.succeed(f"{family} -A DOCKER-USER -j FMF-MICROVM-BRIDGES")
            host.succeed(f"{family} -A FMF-MICROVM-BRIDGES -i br-stale -o br-stale -j ACCEPT")
        host.succeed("systemctl restart docker.service")
        host.wait_for_unit("docker.service")
        host.wait_until_succeeds("test $(docker inspect -f '{{.State.Running}}' dns-client) = true")
        bridge_rules(foreign=True)
        peer_connectivity()

    with subtest("guest origins denied on every fleet SSH port; other services pass"):
        for ns in ["other", "third"]:
            connect(ns, "192.168.50.1", 22, False)
            connect(ns, "192.168.50.1", 2222, False)
            connect(ns, "fd08::1", 22, False)
            connect(ns, "192.168.50.1", 8080, True)
            connect(ns, "fd08::1", 8080, True)
        connect("third", "192.168.50.4", 22, False)

    with subtest("Vault exception belongs to its interface, not its IP"):
        connect("vault", "192.168.50.1", 22, True)
        connect("vault", "fd08::1", 22, False)
        connect("vault", "192.168.50.1", 2222, False)
        connect("vault", "192.168.50.4", 22, False)
        # Prefix exception: inside the prefix allowed, for this guest only.
        connect("vault", "192.168.50.6", 22, True)
        connect("third", "192.168.50.6", 22, False)
        # Move Vault's address to the hostile guest for a complete spoofed
        # handshake attempt (avoids conflicting ARP and tests actual transport).
        host.succeed("ip -n vault addr del 192.168.50.3/24 dev eth0; ip -n other addr add 192.168.50.3/24 dev eth0")
        host.succeed("ip -6 -n other addr add fd08::3/64 dev eth0 nodad; ip neigh flush dev br-test")
        connect("other", "192.168.50.1", 22, False, "192.168.50.3")
        connect("other", "fd08::1", 22, False, "fd08::3")

    with subtest("host-initiated SSH and replies to source port 22 work"):
        connect(None, "192.168.50.4", 22, True)
        connect(None, "fd08::4", 22, True)
        # Guest reply dport is 22 here: an unconditional dport drop breaks it.
        host.succeed("ip netns exec other socat TCP4-LISTEN:8080,reuseaddr,fork EXEC:cat >/dev/null 2>&1 &")
        host.succeed("python -c \"import socket; s=socket.socket(); s.settimeout(3); s.bind(('192.168.50.2',22)); s.connect(('192.168.50.4',8080)); s.sendall(b'reply'); assert s.recv(5)==b'reply'\"")

    def drops():
        rules = json.loads(host.succeed("nft -j list chain bridge fmf_microvm_ssh_isolation guest_ingress"))
        return [expr["counter"]["packets"] for entry in rules["nftables"] if "rule" in entry
                for expr in entry["rule"]["expr"] if "counter" in expr and any("drop" in e for e in entry["rule"]["expr"])]

    with subtest("tagged and fragmented packets cannot bypass guest policy"):
        # Raw Ethernet to bridge MAC, no ARP ambiguity. Each fragmented SYN
        # must be reassembled and counted at the SSH drop rule.
        mac = host.succeed("cat /sys/class/net/br-test/address").strip()
        packets = [
            (0, "[Dot1Q(vlan=10)/IP(src='192.168.50.3',dst='192.168.50.1')/TCP(dport=22,flags='S')]"),
            (0, "[Dot1AD(vlan=10)/Dot1Q(vlan=20)/IP(src='192.168.50.3',dst='192.168.50.1')/TCP(dport=22,flags='S')]"),
            (1, "fragment(IP(src='192.168.50.3',dst='192.168.50.1',id=1234)/TCP(sport=33001,dport=22,flags='S')/Raw(b'x'*64),fragsize=24)"),
            (1, "fragment6(IPv6(src='fd08::3',dst='fd08::1')/IPv6ExtHdrFragment(id=4321)/TCP(sport=33002,dport=22,flags='S')/Raw(b'x'*64),72)"),
            (1, "[IPv6(src='fd08::3',dst='fd08::1')/IPv6ExtHdrDestOpt()/TCP(sport=33003,dport=22,flags='S')]")
        ]
        for counter, expression in packets:
            before = drops()[counter]
            script = f"from scapy.all import *; packets={expression}; sendp([Ether(dst={mac!r})/p for p in packets],iface='eth0',verbose=False)"
            host.succeed("ip netns exec other python -c " + __import__("shlex").quote(script))
            assert drops()[counter] > before, expression

    def docker_dns():
        assert host.succeed("sysctl -n net.ipv4.ip_forward").strip() == "1"
        answer = host.succeed("docker exec dns-client /bin/nslookup gitlab.test")
        assert "192.0.2.10" in answer, answer

    with subtest("Docker DNS and NAT work with guest isolation enabled"):
        docker_dns()
        bridge_rules(foreign=True)
        peer_connectivity()

    with subtest("guard reload preserves externally managed tables and Docker DNS/NAT"):
        host.succeed("nft add table inet external_dynamic")
        host.succeed("nft 'add set inet external_dynamic marker { type ipv4_addr; elements = { 192.0.2.10 }; }'")
        dynamic_table = host.succeed("nft list table inet external_dynamic")
        # Two reloads exercise the add/flush transaction with an existing table.
        host.succeed(f"systemctl reload {guard}")
        host.succeed(f"systemctl reload {guard}")
        check_backend()
        assert host.succeed("nft list table inet external_dynamic") == dynamic_table
        host.succeed("nft list table inet existing_router")
        docker_dns()
        bridge_rules(foreign=True)
        peer_connectivity()
        # Check a fresh container as well as the one alive during reload.
        answer = host.succeed("docker run --rm --network bridge --dns 192.168.50.4 microvm-dns-test:local /bin/nslookup gitlab.test")
        assert "192.0.2.10" in answer, answer
        connect("other", "192.168.50.1", 22, False)
        connect("third", "192.168.50.1", 2222, False)
        connect("other", "fd08::1", 22, False)
        connect("third", "192.168.50.4", 22, False)
        connect("other", "192.168.50.1", 22, False, "192.168.50.3")
        host.succeed("ip -n other addr del 192.168.50.3/24 dev eth0; ip -n vault addr add 192.168.50.3/24 dev eth0; ip neigh flush dev br-test")
        connect("vault", "192.168.50.1", 22, True)
        connect("other", "192.168.50.1", 8080, True)
        connect(None, "192.168.50.4", 22, True)

    with subtest("firewall restart and repeated Docker restart preserve bridge exceptions"):
        host.succeed("systemctl restart ${if useNftables then "nftables" else "firewall"}.service")
        check_backend()
        bridge_rules(foreign=True)
        peer_connectivity()
        docker_dns()
        host.succeed("systemctl restart docker.service")
        host.wait_for_unit("docker.service")
        host.wait_until_succeeds("test $(docker inspect -f '{{.State.Running}}' dns-client) = true")
        bridge_rules(foreign=True)
        peer_connectivity()
        docker_dns()

    ${lib.optionalString (!useNftables) ''
    with subtest("independent guard stop is fail-closed and restart is idempotent"):
        host.succeed(f"systemctl stop {guard}")
        host.succeed("nft list table bridge fmf_microvm_ssh_isolation")
        connect("other", "192.168.50.1", 22, False)
        docker_dns()
        host.succeed(f"systemctl start {guard}")
    ''}

    with subtest("declared non-autostart VM requires a successful initial guard load"):
        host.succeed("systemctl start microvm@vm-other.service")
        host.succeed(f"systemctl stop microvm@vm-other.service {guard}")
        host.succeed(f"mkdir -p /run/systemd/system/{guard}.d")
        host.succeed(f"printf '[Service]\\nExecStart=\\nExecStart=/run/current-system/sw/bin/false\\n' > /run/systemd/system/{guard}.d/fail.conf")
        host.succeed("systemctl daemon-reload")
        host.fail("systemctl start microvm@vm-other.service")
        host.fail("systemctl is-active microvm@vm-other.service")
  '';
};
in pkgs.linkFarm "microvm-ssh-isolation-backends" (map (backend: {
  name = backend;
  path = testBackend backend;
}) ["iptables" "nftables"])
