# Size and SHA-256 of every file, from Strata's own tables (terminal/setup.py and terminal/strata_control/*_family.py at
# v0.2.49) and, for DeepSeek, the Hugging Face API. To add or update a file, compare both sources:
#   curl -s "https://huggingface.co/api/models/<repo>/tree/<revision>?recursive=true"   (.size and .lfs.oid)
#
# DeepSeek: upstream downloads from `main`; the revision here is the `main` of 2027-01-01.
# Coder: upstream has moved to a newer revision with another shard 1 (bba88856); this is still the 2026-10 one.
# Picture readers (mmproj) are not listed: no text-only instance uses them.
{
  revisions = {
    "ISTA-DASLab/Qwen3.8-Flash-Next-GSQ-RCO-GGUF" = "ed59f92082b1e93c0e96d60a8b11aab089b52f09";
    "ISTA-DASLab/Qwen3.8-Flash-Next-GSQ-RCO-Coder-GGUF" = "5348543e0147355ac9cbcb031184a3546350988e";
    "unsloth/Qwen3.8-Flash-Next-GGUF" = "38bb39ee97821de2c9009abb7e93950eec396e66";
    "ISTA-DASLab/DeepSeek-V4.1-Flash-1214-GSQ-RCO-GGUF" = "02631ea947c2548e52b520d72a8fe63d43804bf5";
    "ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF" = "57c1c9fe6aeb68330d48cbe970f17e514896ba88";
  };

  # file name -> size in bytes and SHA-256 (hex)
  files = {
    "DeepSeek-V4.1-Flash-1214-Engram-IQ4_NL.gguf" = { size = 110595290720; sha256 = "ddac0174e07f396ddf1933e651b6e595681cadee1bb8719179ccae79fd3c214a"; };
    "DeepSeek-V4.1-Flash-1214-GSQ-RCO-IQ1_S-00001-of-00005.gguf" = { size = 5779749; sha256 = "ff517301221edbf118db71da53ac416d99e2b0de1222eab9d75d633e1b44e3f2"; };
    "DeepSeek-V4.1-Flash-1214-GSQ-RCO-IQ1_S-00002-of-00005.gguf" = { size = 20674880256; sha256 = "57b587cdfea6fcb396cd8935a9accc7d696a062d7cf8c90e1861d28b364a806e"; };
    "DeepSeek-V4.1-Flash-1214-GSQ-RCO-IQ1_S-00003-of-00005.gguf" = { size = 19119145088; sha256 = "5579211f9f7efe8cbdeac62a7ddf322b614a2600f0dffb8a740be216036e30fe"; };
    "DeepSeek-V4.1-Flash-1214-GSQ-RCO-IQ1_S-00004-of-00005.gguf" = { size = 39443632000; sha256 = "888a290b3c3462187c3bd5ea44bc19c90c54f9e8decd8ebe8dad27ce1ec2e564"; };
    "DeepSeek-V4.1-Flash-1214-GSQ-RCO-IQ1_S-00005-of-00005.gguf" = { size = 24596993728; sha256 = "d7b32ac2e780d6fe4ccd9785c41d380df6c7b003d7d737f4f72c301152a15db8"; };
    "dspark-DeepSeek-V4.1-Flash-1214-MXFP4.gguf" = { size = 8506280032; sha256 = "f8ce47f0f921eadd18993bfbbefb90d8382b47fc18e2379a487473035adb9bdd"; };
    "Qwen4-35B-A3B-GSQ-RCO-IQ3_XXS-00001-of-00002.gguf" = { size = 15537914144; sha256 = "6c9edd5ee7913f23bb57160408b0f9c7acf9d92354b84dcaba7bdbc0a0e5b033"; };
    "Qwen4-35B-A3B-ngram-Q8_0.gguf" = { size = 21760487616; sha256 = "537fac733dd303202d4d13e517fd27eb0726b4e6452a45ae6540fa5db067ba0e"; };
    "Qwen3.8-Flash-Next-GSQ-RCO-IQ1_M-00001-of-00002.gguf" = { size = 29608446496; sha256 = "e11083ba855e7666b48ea3f2db6a9c3a20c18751a012cc24f948de91b7087fad"; };
    "Qwen3.8-Flash-Next-GSQ-RCO-IQ1_M-00002-of-00002.gguf" = { size = 28800138432; sha256 = "316b46f3a2dbd68c900f43136ab9449f9dcc3725dfd8c794847c204bc161e113"; };
    "Qwen3.8-Flash-Next-GSQ-RCO-IQ2_XS-00001-of-00002.gguf" = { size = 39225954592; sha256 = "92cee27ae5bbadcd732416a0f7a7f0acc092399dbbe8f5a5efa707c2ec0a49d7"; };
    "Qwen3.8-Flash-Next-GSQ-RCO-IQ2_XS-00002-of-00002.gguf" = { size = 28800138432; sha256 = "316b46f3a2dbd68c900f43136ab9449f9dcc3725dfd8c794847c204bc161e113"; };
    "Qwen3.8-Flash-Next-GSQ-RCO-IQ3_S-00001-of-00002.gguf" = { size = 54817524224; sha256 = "4c1eb2ceb4915e1192f4f386021897bde56a97f40a0bb78bb86465e0f7d2aca3"; };
    "Qwen3.8-Flash-Next-GSQ-RCO-IQ3_S-00002-of-00002.gguf" = { size = 28800138432; sha256 = "316b46f3a2dbd68c900f43136ab9449f9dcc3725dfd8c794847c204bc161e113"; };
    "Qwen3.8-Flash-Next-GSQ-RCO-IQ3_XXS-00001-of-00002.gguf" = { size = 47039860096; sha256 = "219ea929900dfa9ef091f3aa473fdba6874b65fcb36526d7d851ac9e95856d15"; };
    "Qwen3.8-Flash-Next-GSQ-RCO-IQ3_XXS-00002-of-00002.gguf" = { size = 28800138432; sha256 = "316b46f3a2dbd68c900f43136ab9449f9dcc3725dfd8c794847c204bc161e113"; };
    "Qwen3.8-Flash-Next-GSQ-RCO-Q2_0-00001-of-00002.gguf" = { size = 37623740192; sha256 = "69820c02ec7d0b45ef2ebb19d6620299db749fe2aded7f39f93c6b88b199b720"; };
    "Qwen3.8-Flash-Next-GSQ-RCO-Q2_0-00002-of-00002.gguf" = { size = 28800138432; sha256 = "316b46f3a2dbd68c900f43136ab9449f9dcc3725dfd8c794847c204bc161e113"; };
    "Qwen3.8-Flash-Next-Q8_0-00001-of-00006.gguf" = { size = 10946624; sha256 = "2dabcbb53ca537a7947bc7d20414fd464eeaf4d66d43021b5b2556cc87544ad2"; };
    "Qwen3.8-Flash-Next-Q8_0-00002-of-00006.gguf" = { size = 682434912; sha256 = "494ca4ed3dbf97bc28da88af3890b8877b9032f909812d00c0526a9ca5e91d2e"; };
    "Qwen3.8-Flash-Next-Q8_0-00003-of-00006.gguf" = { size = 54400261312; sha256 = "34efd79a80a1ce540a517a5d56171924b66ce1c38b04c904f17ad6d8ef17cf20"; };
    "Qwen3.8-Flash-Next-Q8_0-00004-of-00006.gguf" = { size = 49446841216; sha256 = "bfa634025fabbd2658bf7694bc80b90e571699c768723f844c934c7ef06c691a"; };
    "Qwen3.8-Flash-Next-Q8_0-00005-of-00006.gguf" = { size = 49668930400; sha256 = "232a8f14cc0fa4262e7efe8593774b136fe40909e39c7a020342ddaa27259a97"; };
    "Qwen3.8-Flash-Next-Q8_0-00006-of-00006.gguf" = { size = 34015618784; sha256 = "538a93bca918064983409a41187ad4c68640f9aced6f29564da8f551bf86d7a5"; };
    "Qwen3.8-Flash-Next-UD-IQ4_XS-00001-of-00003.gguf" = { size = 10946624; sha256 = "5ce89370720f8bf90890f439361282104c1aa1482d4013bb9a50923e758e71a4"; };
    "Qwen3.8-Flash-Next-UD-IQ4_XS-00002-of-00003.gguf" = { size = 49835229856; sha256 = "577a38a2392b40ca2193cea502e1d92f60b8cd370675d308e0ec21885d9daaa7"; };
    "Qwen3.8-Flash-Next-UD-IQ4_XS-00003-of-00003.gguf" = { size = 43836407744; sha256 = "d4634e6d84f0ebb0940be15c90d3790bf6464e3dea3a1cddc567dc0e83ad8833"; };
    "Qwen3.8-Flash-Next-UD-Q4_K_XL-00001-of-00004.gguf" = { size = 10946624; sha256 = "4448186216b3af4cc558bbce2c3213f01608f8f8b2e5267a9767971dd3ec8082"; };
    "Qwen3.8-Flash-Next-UD-Q4_K_XL-00002-of-00004.gguf" = { size = 49859583136; sha256 = "3f342f1c1580473f1ee94ddd5b28206e8c07a70fa1a366f59d1d6c922919a6c9"; };
    "Qwen3.8-Flash-Next-UD-Q4_K_XL-00003-of-00004.gguf" = { size = 49376141504; sha256 = "56758f40269cad5cd9b0d3d6fbae0f40f6d5be6de49e4ab392dbe83157d9cbd3"; };
    "Qwen3.8-Flash-Next-UD-Q4_K_XL-00004-of-00004.gguf" = { size = 12087983520; sha256 = "753bda48b98ba4f1636134a90a967de1b2d3908a236c026e464777342e53510a"; };
    "Qwen3.8-Flash-Next-UD-Q5_K_XL-00001-of-00006.gguf" = { size = 10946618; sha256 = "610922cdb1afe1094e95d7a3e86b12ee33317ebbf7320ac9344e21b6ae4bb69f"; };
    "Qwen3.8-Flash-Next-UD-Q5_K_XL-00002-of-00006.gguf" = { size = 682434912; sha256 = "494ca4ed3dbf97bc28da88af3890b8877b9032f909812d00c0526a9ca5e91d2e"; };
    "Qwen3.8-Flash-Next-UD-Q5_K_XL-00003-of-00006.gguf" = { size = 54400261312; sha256 = "34efd79a80a1ce540a517a5d56171924b66ce1c38b04c904f17ad6d8ef17cf20"; };
    "Qwen3.8-Flash-Next-UD-Q5_K_XL-00004-of-00006.gguf" = { size = 49990245824; sha256 = "9ee6bbe462e6830864382d629101490625b1c95afa15492b7ad550c7bed2dd13"; };
    "Qwen3.8-Flash-Next-UD-Q5_K_XL-00005-of-00006.gguf" = { size = 49882416192; sha256 = "0b2437f661f584030cb5aeb8fb1bb70f6422518a6746bfcc0304167c7b6b8beb"; };
    "Qwen3.8-Flash-Next-UD-Q5_K_XL-00006-of-00006.gguf" = { size = 3320101792; sha256 = "55dd96c5ad0863b06b6393151b9ad0ac727b8d58a62e02a296ca5d5ddbfee4a3"; };
    "Qwen3.8-Flash-Next-UD-Q6_K_XL-00001-of-00006.gguf" = { size = 10946624; sha256 = "8bdc6bad55b6699f46f60708829932ff4018d7ac9bd309c388534fa31753bdb7"; };
    "Qwen3.8-Flash-Next-UD-Q6_K_XL-00002-of-00006.gguf" = { size = 682434912; sha256 = "494ca4ed3dbf97bc28da88af3890b8877b9032f909812d00c0526a9ca5e91d2e"; };
    "Qwen3.8-Flash-Next-UD-Q6_K_XL-00003-of-00006.gguf" = { size = 54400261312; sha256 = "34efd79a80a1ce540a517a5d56171924b66ce1c38b04c904f17ad6d8ef17cf20"; };
    "Qwen3.8-Flash-Next-UD-Q6_K_XL-00004-of-00006.gguf" = { size = 49814108512; sha256 = "0ea4b599880a5a52fcd9c188ba1443f646c69c96571904ddbd6a79246a01a997"; };
    "Qwen3.8-Flash-Next-UD-Q6_K_XL-00005-of-00006.gguf" = { size = 49419317344; sha256 = "9948e81ae8368144b135a7403d8c0f2cf9a6c2f9f692313865855b2832e696c9"; };
    "Qwen3.8-Flash-Next-UD-Q6_K_XL-00006-of-00006.gguf" = { size = 14838313984; sha256 = "e4ae255234f42b18012f6d6eec5bf615b57479b7e0a0233c47436a321ffeec3f"; };
  };
}
