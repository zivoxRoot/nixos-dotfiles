{ pkgs, ... }:

let
  model = pkgs.fetchurl {
    url = "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-small-q5_1.bin";
    hash = "sha256-roXkqTXXpWe9EC/lWvwWu1lb22GOEbL8dZG8CBIEEbs=";
  };

  stt-toggle = pkgs.writeShellApplication {
    name = "stt-toggle";
    runtimeInputs = with pkgs; [
      whisper-cpp
      wtype
      pipewire
      util-linux
      coreutils
      gnused
    ];
    runtimeEnv.STT_MODEL = model;
    text = builtins.readFile ./stt-toggle.sh;
  };
in
{
  home.packages = [ stt-toggle ];
}
