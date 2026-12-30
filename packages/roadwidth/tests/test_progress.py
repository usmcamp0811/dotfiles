"""The bars of a terminal. The other tests run without one."""

from roadwidth.progress import Display


def test_bars_on_a_terminal(monkeypatch, capsys):
    monkeypatch.setenv("FORCE_COLOR", "1")  # makes rich treat the output as a terminal
    with Display(True) as display:
        assert display.bars
        phase = display.phase("Measure", 10, "segments")
        phase.resume_from(4)
        display.bars.refresh()
        phase.advance(6, "Main Street")
        display.bars.refresh()
        phase.finish("finished")
    assert "finished" in capsys.readouterr().err
