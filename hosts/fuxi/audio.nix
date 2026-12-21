{ pkgs, ... }:

let
  dolbyIr = pkgs.fetchurl {
    url = "https://raw.githubusercontent.com/taprobane99/Lenovo-Yoga-Slim-7x-Dolby-Linux-Audio/3527277ddae46997713a401129acf3917b322eb7/Dolby-Music-Balanced.wav";
    sha256 = "1qh4pc1j1bkiwkcb8hhp5nam3qja94y1vmbahh83x0m95vxs1v4x";
  };

  # BIOS NHCN60WW reports product_family=INVALID, so upstream UCM fails to match Slim 7x;
  # also clamp WSA8845 PA/RX gain to 7.3.x limits and disable hardware compressor.
  slim7xUcm = pkgs.runCommand "slim7x-alsa-ucm-conf" { } ''
        mkdir -p $out/share/alsa/ucm2
        cp -a ${pkgs.alsa-ucm-conf}/share/alsa/ucm2/. $out/share/alsa/ucm2/
        chmod -R u+w $out/share/alsa/ucm2

        substituteInPlace $out/share/alsa/ucm2/Qualcomm/x1e80100/x1e80100.conf \
          --replace-fail \
            'Define.DMI_info "''${sys:devices/virtual/dmi/id/board_vendor}-''${sys:devices/virtual/dmi/id/product_family}-''${sys:devices/virtual/dmi/id/board_name}"' \
            'Define.DMI_info "''${sys:devices/virtual/dmi/id/board_vendor}-''${sys:devices/virtual/dmi/id/product_family}-''${sys:devices/virtual/dmi/id/product_version}-''${sys:devices/virtual/dmi/id/product_name}-''${sys:devices/virtual/dmi/id/board_name}"'

        substituteInPlace $out/share/alsa/ucm2/codecs/wsa884x/four-speakers/SpeakerSeq.conf \
          --replace-fail "PA Volume' 12" "PA Volume' 6" \
          --replace-fail "COMP Switch' 1" "COMP Switch' 0"

        substituteInPlace $out/share/alsa/ucm2/codecs/wsa884x/four-speakers/DefaultEnableSeq.conf \
          --replace-fail "COMP Switch' 1" "COMP Switch' 0" \
          --replace-fail "TweeterRight WSA MODE' 0\"" "TweeterRight WSA MODE' 0\"
    	cset \"name='WooferLeft PA Volume' 6\"
    	cset \"name='TweeterLeft PA Volume' 6\"
    	cset \"name='WooferRight PA Volume' 6\"
    	cset \"name='TweeterRight PA Volume' 6\""

        substituteInPlace $out/share/alsa/ucm2/codecs/qcom-lpass/wsa-macro/four-speakers/init.conf \
          --replace-fail "Digital Volume' 84" "Digital Volume' 81"

        # Slim 7x AudioReach topology requires 4-channel capture on VA_CODEC_DMA_TX_0 (2-ch returns -EINVAL).
        substituteInPlace $out/share/alsa/ucm2/Qualcomm/x1e80100/Slim7x-HiFi.conf \
          --replace-fail 'CapturePCM "hw:''${CardId},3"' 'CaptureChannels 4
    		CapturePCM "hw:''${CardId},3"'
  '';

  ucmPath = "${slim7xUcm}/share/alsa/ucm2";

  speakerDspConfig =
    pkgs.writeTextDir "share/pipewire/filter-chain.conf.d/99-slim7x-speakers-dsp.conf"
      (
        builtins.toJSON {
          "context.modules" = [
            {
              name = "libpipewire-module-filter-chain";
              args = {
                "node.description" = "Yoga Slim 7x Speakers";
                "media.name" = "Yoga Slim 7x Speakers";
                "filter.graph" = {
                  nodes = [
                    {
                      type = "lv2";
                      name = "bassex";
                      plugin = "https://chadmed.au/bankstown";
                      control = {
                        bypass = 0;
                        amt = 1.2;
                        sat_second = 1.3;
                        sat_third = 2.5;
                        blend = 1.0;
                        ceil = 200.0;
                        floor = 20.0;
                        final_hp = 140.0; # Protects micro-woofers from sub-bass over-excursion
                      };
                    }
                    {
                      type = "lv2";
                      name = "ell";
                      plugin = "http://lsp-plug.in/plugins/lv2/loud_comp_stereo";
                      control = {
                        input = 1.0;
                        fft = 2;
                      };
                    }
                    {
                      type = "builtin";
                      name = "conv_l";
                      label = "convolver";
                      config = {
                        filename = "${dolbyIr}";
                        channel = 0;
                      };
                    }
                    {
                      type = "builtin";
                      name = "conv_r";
                      label = "convolver";
                      config = {
                        filename = "${dolbyIr}";
                        channel = 1;
                      };
                    }
                    {
                      type = "lv2";
                      name = "sbc";
                      plugin = "http://lsp-plug.in/plugins/lv2/compressor_stereo";
                      control = {
                        g_in = 0.3162;
                        al = 0.3162;
                        cr = 8;
                        at = 5;
                        rt = 50;
                        kn = 0.5012;
                      };
                    }
                    {
                      type = "lv2";
                      name = "mbc";
                      plugin = "http://lsp-plug.in/plugins/lv2/mb_compressor_stereo";
                      control = {
                        envb = 0;
                        cbe_1 = 1;
                        sf_1 = 250.0;
                        cbe_2 = 1;
                        sf_2 = 1250.0;
                        cbe_3 = 1;
                        sf_3 = 5000.0;
                        ce_0 = 1;
                        al_0 = 0.15849;
                        cr_0 = 3.0;
                        at_0 = 150.0;
                        rt_0 = 3000.0;
                        kn_0 = 0.25119;
                        mk_0 = 1.58489;
                        ce_1 = 1;
                        al_1 = 0.06310;
                        cr_1 = 2.0;
                        at_1 = 150.0;
                        rt_1 = 2000.0;
                        kn_1 = 0.35481;
                        mk_1 = 1.58489;
                        ce_2 = 1;
                        al_2 = 0.06310;
                        cr_2 = 2.0;
                        at_2 = 100.0;
                        rt_2 = 1500.0;
                        kn_2 = 0.35481;
                        mk_2 = 1.58489;
                        ce_3 = 1;
                        al_3 = 0.06310;
                        cr_3 = 2.5;
                        at_3 = 80.0;
                        rt_3 = 1200.0;
                        kn_3 = 0.35481;
                        mk_3 = 1.58489;
                      };
                    }
                    {
                      type = "lv2";
                      name = "crossover";
                      plugin = "http://lsp-plug.in/plugins/lv2/crossover_stereo";
                      control = {
                        sf_1 = 400.0;
                        frs_1 = 2; # LR4 24 dB/oct split: band0 -> woofers, band1 -> tweeters
                        frs_2 = 0;
                        frs_3 = 0;
                        frs_4 = 0;
                        frs_5 = 0;
                        frs_6 = 0;
                        frs_7 = 0;
                      };
                    }
                    {
                      type = "lv2";
                      name = "limiter_f";
                      plugin = "http://lsp-plug.in/plugins/lv2/limiter_stereo";
                      control = {
                        alr = 0;
                        th = 0.89125; # Hard -1.0 dBFS ceiling
                        at = 2;
                        rt = 8;
                        lk = 4;
                        ovs = 6;
                      };
                    }
                    {
                      type = "lv2";
                      name = "limiter_r";
                      plugin = "http://lsp-plug.in/plugins/lv2/limiter_stereo";
                      control = {
                        alr = 0;
                        th = 0.89125; # Hard -1.0 dBFS ceiling
                        at = 2;
                        rt = 8;
                        lk = 4;
                        ovs = 6;
                      };
                    }
                  ];
                  links = [
                    {
                      output = "bassex:out_l";
                      input = "ell:in_l";
                    }
                    {
                      output = "bassex:out_r";
                      input = "ell:in_r";
                    }
                    {
                      output = "ell:out_l";
                      input = "conv_l:In";
                    }
                    {
                      output = "ell:out_r";
                      input = "conv_r:In";
                    }
                    {
                      output = "conv_l:Out";
                      input = "sbc:in_l";
                    }
                    {
                      output = "conv_r:Out";
                      input = "sbc:in_r";
                    }
                    {
                      output = "sbc:out_l";
                      input = "mbc:in_l";
                    }
                    {
                      output = "sbc:out_r";
                      input = "mbc:in_r";
                    }
                    {
                      output = "mbc:out_l";
                      input = "crossover:in_l";
                    }
                    {
                      output = "mbc:out_r";
                      input = "crossover:in_r";
                    }
                    {
                      output = "crossover:band0l";
                      input = "limiter_f:in_l";
                    }
                    {
                      output = "crossover:band0r";
                      input = "limiter_f:in_r";
                    }
                    {
                      output = "crossover:band1l";
                      input = "limiter_r:in_l";
                    }
                    {
                      output = "crossover:band1r";
                      input = "limiter_r:in_r";
                    }
                  ];
                  inputs = [
                    "bassex:in_l"
                    "bassex:in_r"
                  ];
                  outputs = [
                    "limiter_f:out_l"
                    "limiter_f:out_r"
                    "limiter_r:out_l"
                    "limiter_r:out_r"
                  ];
                };
                "capture.volumes" = [
                  {
                    control = "ell:volume";
                    min = -47.5;
                    max = 0.0;
                    scale = "cubic";
                  }
                ];
                "capture.props" = {
                  "node.name" = "audio_effect.slim7x_speakers";
                  "media.class" = "Audio/Sink";
                  "audio.channels" = 2;
                  "audio.position" = [
                    "FL"
                    "FR"
                  ];
                  "device.api" = "dsp";
                  "node.virtual" = false;
                  "priority.session" = 1500;
                  "device.icon-name" = "audio-speakers";
                };
                "playback.props" = {
                  "node.name" = "effect_output.slim7x_speakers";
                  "node.description" = "Slim 7x Speakers DSP Out";
                  "media.name" = "Slim 7x Speakers DSP Out";
                  "target.object" = "alsa_output.platform-sound.HiFi__Speaker__sink";
                  "node.dont-fallback" = true;
                  "node.passive" = true;
                  "audio.channels" = 4;
                  "audio.position" = [
                    "FL"
                    "FR"
                    "RL"
                    "RR"
                  ];
                };
              };
            }
          ];
        }
      );
in
{
  environment.sessionVariables.ALSA_CONFIG_UCM2 = ucmPath;

  systemd.user.services.pipewire.environment.ALSA_CONFIG_UCM2 = ucmPath;
  systemd.user.services.wireplumber.environment.ALSA_CONFIG_UCM2 = ucmPath;
  systemd.user.services.filter-chain = {
    wantedBy = [ "wireplumber.service" ];
    after = [ "wireplumber.service" ];
    requires = [ "wireplumber.service" ];
    # PipeWire/WirePlumber are Type=simple; wait until the speaker sink exists and pin it at unity gain.
    serviceConfig.ExecStartPre = pkgs.writeShellScript "wait-for-slim7x-speaker" ''
      for _ in $(${pkgs.coreutils}/bin/seq 1 50); do
        RAW_ID=$(${pkgs.pipewire}/bin/pw-dump Node 2>/dev/null | ${pkgs.jq}/bin/jq -r 'first(.[] | select(.info.props."node.name" == "alsa_output.platform-sound.HiFi__Speaker__sink") | .id) // empty')
        if [ -n "$RAW_ID" ]; then
          ${pkgs.wireplumber}/bin/wpctl set-volume "$RAW_ID" 1.0 || true
          exit 0
        fi
        ${pkgs.coreutils}/bin/sleep 0.2
      done
    '';
  };

  services.pipewire.configPackages = [ speakerDspConfig ];

  services.pipewire.extraLv2Packages = with pkgs; [
    bankstown-lv2
    lsp-plugins
  ];

  services.pipewire.wireplumber.extraConfig."51-slim7x-speakers" = {
    "monitor.alsa.rules" = [
      {
        matches = [
          { "device.name" = "alsa_card.platform-sound"; }
        ];
        actions."update-props" = {
          "device.routes.default-sink-volume" = 1.0; # Keep hidden ALSA sink at unity behind DSP limiter
        };
      }
      {
        matches = [
          { "node.name" = "~alsa_output\\.platform-sound\\..*Speaker.*"; }
        ];
        actions."update-props" = {
          "media.class" = "Audio/Sink/Internal"; # Hide raw 4-ch sink from UIs; filter-chain targets it directly
          "api.alsa.disable-mixer" = true; # Keep WSA8845 PA gain locked at UCM 0 dB
          "api.alsa.soft-mixer" = true;
          "priority.session" = 500;
        };
      }
      {
        matches = [
          { "node.name" = "~alsa_input\\.platform-sound\\..*Mic.*"; }
        ];
        actions."update-props" = {
          # Route matched front stereo DMIC0/DMIC1 to FL/FR and mark unused slots AUX so stereo/mono apps don't attenuate.
          "audio.position" = [
            "FL"
            "FR"
            "AUX0"
            "AUX1"
          ];
        };
      }
    ];
  };
}
