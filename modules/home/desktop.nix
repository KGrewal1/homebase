# Desktop environment shared by every user on neptune: apps, shell, COSMIC.
# Personal settings (git identity, signing key) go in kirpal.nix / randeep.nix.
# Shared CLI tools come from modules/dev (same set as the Docker images);
# everything desktop-specific lives here.
#
# `pkgs` here auto-updates every 4 h, 3 days behind the channel except for the
# names in packages/trusted.nix.
# `pkgsBase` is the system's set, for things too heavy to move that often.
{ pkgs, pkgsBase, lib, inputs, base, ... }:

let
  # Container coreutils swap is fine in Docker, but keep GNU coreutils on the desktop.
  devTools = builtins.filter (p: !(lib.hasPrefix "uutils" (lib.getName p))) base.packages;

  # Repo zellij config with this machine's tweaks (Wayland clipboard, no tips)
  zellijConfig = builtins.replaceStrings
    [ "// copy_command \"pbcopy\"\n" "// show_startup_tips false" ]
    [ "copy_command \"wl-copy\"\n" "show_startup_tips false" ]
    (builtins.readFile ../dev/zellij/config.kdl);

  # anydoc (firecrawl) is a library only; this gives it a pandoc-style CLI:
  #   anydoc report.docx > report.md      cat slides.pptx | anydoc
  anydoc = pkgs.writers.writePython3Bin "anydoc"
    { libraries = [ pkgs.python3Packages.firecrawl-anydoc ]; }
    ''
      import sys

      import anydoc

      for path in sys.argv[1:] or ["-"]:
          if path == "-":
              data = sys.stdin.buffer.read()
              sys.stdout.write(anydoc.to_markdown_bytes(data))
          else:
              sys.stdout.write(anydoc.to_markdown(path))
    '';
in
{
  imports = [
    inputs.nix-index-database.homeModules.nix-index
    inputs.cosmic-manager.homeManagerModules.cosmic-manager
  ];

  home.stateVersion = "26.11";

  # starship.toml etc. from modules/dev; fish and zellij are handled below
  xdg.configFile = builtins.removeAttrs base.configFiles [ "fish/config.fish" "zellij/config.kdl" ]
    // { "zellij/config.kdl".text = zellijConfig; };

  home.sessionPath = [
    "$HOME/.cargo/bin"
    "$HOME/.local/bin"
    "$HOME/bin"
    "$HOME/.elan/bin"
  ];

  # ── Shell ─────────────────────────────────────────────
  programs.fish = {
    enable = true;
    shellAliases = {
      ls = "eza";
      find = "fd";
      du = "dust";
      zj = "zellij";
      tunnel = "code tunnel";
    };
  };
  programs.starship.enable = true; # reads ~/.config/starship.toml from the repo
  programs.direnv = {
    enable = true;
    nix-direnv.enable = true; # `use flake` in .envrc, cached
  };
  programs.zoxide.enable = true; # `z <dir>`
  programs.nix-index.enable = true;
  programs.nix-index-database.comma.enable = true; # `, <cmd>` runs without installing

  programs.helix = {
    enable = true;
    settings.editor.default-yank-register = "+"; # y/p use the system clipboard
  };

  # ── Terminal: Alacritty, opens straight into zellij ──
  programs.alacritty = {
    enable = true;
    theme = "hyper";
    settings = {
      font.size = 14;
      # "Mono" variant, not plain "Hack Nerd Font": the non-Mono Nerd Fonts
      # ship double-width icon glyphs, which knock the terminal's character
      # grid out of alignment and make zellij's pane borders look ragged.
      font.normal.family = "Hack Nerd Font Mono";
      selection.save_to_clipboard = true;
      terminal.shell.program = "zellij";
    };
  };

  # ── COSMIC desktop (cosmic-manager) ───────────────────
  wayland.desktopManager.cosmic = {
    enable = true;

    # ── Never suspend ─────────────────────────────────
    # COSMIC's idle defaults suspend the machine after 3 minutes on AC
    # (suspend_on_ac_time = 180000 ms), which drops Claude Code remote
    # control, Tailscale SSH and any long-running job. This is a desktop;
    # suspending it buys nothing. `value = null` is RON `None` -> never.
    # Screen still blanks on its own, which is all we actually wanted.
    idle = {
      screen_off_time = {
        __type = "optional";
        value = 900000; # 15 min, display off only — does not suspend
      };
      suspend_on_ac_time = {
        __type = "optional";
        value = null; # None: never auto-suspend
      };
      suspend_on_battery_time = {
        __type = "optional";
        value = null; # no battery on this box, but keep it explicit
      };
    };

    # COSMIC's "Terminal" action (Super+T, and Ctrl+Alt+T below) opens
    # cosmic-term — a plain shell. Alacritty is still installed, but it
    # execs straight into zellij, which is not what you want from a
    # "give me a terminal" keystroke.
    systemActions = {
      __type = "map";
      value = [
        {
          key = { __type = "enum"; variant = "Terminal"; };
          value = "cosmic-term";
        }
      ];
    };

    # Ubuntu habits: Ctrl+Alt+T for a terminal, Ctrl+Alt+1-4 for workspaces.
    #
    # Arrow-key layout, reworked so nothing collides. COSMIC's stock layout
    # puts Focus on Super+arrows, and because workspaces are stacked
    # *vertically*, Focus(Up)/Focus(Down) silently roll over into the
    # neighbouring workspace once there is no window that way — which is the
    # "Super+Up flicks through workspaces" problem. So:
    #
    #   Super+Up          Maximize (toggles, so it also restores)
    #   Super+Down        ToggleWindowFloating
    #   Super+Left/Right  Focus left/right  (default; horizontal, never
    #                     crosses a workspace, so it is safe to keep)
    #   Super+Shift+arrow switch workspace   (was Move)
    #   Super+Alt+arrow   move window        (rehomed from Super+Shift)
    #
    # Super+Ctrl+arrows stay on workspace switching as COSMIC ships them —
    # harmless duplicates of Super+Shift, not clashes.
    shortcuts =
      let
        enum = variant: { __type = "enum"; inherit variant; };
        dir = variant: payload: {
          __type = "enum";
          inherit variant;
          value = [ (enum payload) ];
        };
      in
      [
        {
          key = "Ctrl+Alt+T";
          action = dir "System" "Terminal";
        }
        {
          key = "Super+Up";
          action = enum "Maximize";
        }
        {
          key = "Super+Down";
          action = enum "ToggleWindowFloating";
        }
      ]
      # Workspace switching onto Super+Shift. These override the stock
      # Super+Shift+arrow Move bindings, which move to Super+Alt below.
      ++ map (k: { key = "Super+Shift+${k}"; action = enum "PreviousWorkspace"; }) [ "Up" "Left" ]
      ++ map (k: { key = "Super+Shift+${k}"; action = enum "NextWorkspace"; }) [ "Down" "Right" ]
      # Move window, displaced off Super+Shift. Super+Alt was free apart
      # from Super+Alt+Escape (Terminate).
      ++ map
        ({ k, d }: { key = "Super+Alt+${k}"; action = dir "Move" d; })
        [
          { k = "Up"; d = "Up"; }
          { k = "Down"; d = "Down"; }
          { k = "Left"; d = "Left"; }
          { k = "Right"; d = "Right"; }
        ]
      ++ map (n: {
        key = "Ctrl+Alt+${toString n}";
        action = { __type = "enum"; variant = "Workspace"; value = [ n ]; };
      }) [ 1 2 3 4 ]
      # ── Keep COSMIC off the letter keys ───────────────────
      # COSMIC ships 41 letter-key bindings and every single one is on
      # Super — not one is on bare Alt. The hjkl families below are
      # exact duplicates of the Super+arrow bindings kept above, so
      # disabling them costs nothing and guarantees Super+<letter> can
      # never shadow a terminal binding. Super+f (System(HomeFolder))
      # goes too; reach Files from the launcher instead.
      #
      # NB: this does not affect Alt+<letter>. COSMIC never grabbed
      # those, so zellij's Alt+h/j/k/l and Alt+f already reach it.
      ++ map (k: { key = k; action = enum "Disable"; }) (
        [ "Super+f" ]
        ++ lib.concatMap (m: map (k: m + k) [ "h" "j" "k" "l" ]) [
          "Super+"
          "Super+Shift+"
          "Super+Ctrl+"
          "Super+Alt+"
          "Super+Shift+Alt+"
        ]
      );
  };

  # ── Clipboard ─────────────────────────────────────────
  # Wayland has two selections: CLIPBOARD (Ctrl+C / Ctrl+Shift+C) and
  # PRIMARY (select text / middle-click / Shift+Insert).
  #
  # There used to be a `clipboard-unify` service here running
  #   wl-paste --primary --watch wl-copy
  # to collapse them into one. That is why Ctrl+C/Ctrl+V and
  # Shift+Insert fought each other: *any* selection anywhere — including
  # merely dragging across text in a terminal — immediately overwrote
  # CLIPBOARD, destroying whatever you had deliberately copied. Removed.
  #
  # Alacritty's selection.save_to_clipboard still mirrors selections into
  # CLIPBOARD, but only within Alacritty, which is predictable.
  services.cliphist.enable = true; # history: `cliphist list`

  # ── Git + GPG ─────────────────────────────────────
  programs.git = {
    enable = true;
    lfs.enable = true;
    ignores = [ "/target" "/.idea" "/.vscode" "**/.claude/settings.local.json" ];
    settings.init.defaultBranch = "master";
  };
  programs.gpg.enable = true;
  services.gpg-agent = {
    enable = true;
    pinentry.package = pkgs.pinentry-gnome3;
  };

  # ── Window buttons in GTK client-side decorations ─────
  # Firefox (and other GTK apps that draw their own titlebar) read
  # gtk-decoration-layout to decide which buttons to show. COSMIC sets no
  # such key, and GTK's built-in fallback is close-only — hence Firefox
  # having no minimise or maximise button. Themes/fonts are left alone so
  # COSMIC keeps control of appearance.
  gtk = {
    enable = true;
    gtk3.extraConfig."gtk-decoration-layout" = "appmenu:minimize,maximize,close";
    gtk4.extraConfig."gtk-decoration-layout" = "appmenu:minimize,maximize,close";
  };

  # ── Packages ──────────────────────────────────────────
  home.packages = devTools ++ (with pkgs; [
    # Rust: rustup keeps per-project rust-toolchain.toml working
    rustup
    cargo-nextest
    cargo-watch
    cargo-expand
    # tests fail in nixpkgs (rustc/LLVM profraw version mismatch); the tool itself is fine
    (pkgsBase.cargo-llvm-cov.overrideAttrs { doCheck = false; })
    cargo-flamegraph
    cargo-binstall
    cargo-udeps
    cargo-audit
    cargo-release
    cargo-make
    cargo-generate
    cargo-bloat
    cargo-dist
    cargo-cross
    cargo-fuzz
    cargo-tarpaulin
    cargo-vet
    cargo-update
    cargo-show-asm
    cargo-geiger
    cargo-lambda
    cargo-pgo
    cargo-rdme
    cargo-shuttle
    cargo-wizard
    cargo-auditable
    cargo-clean-recursive
    oranda
    kondo # clean old target/ dirs
    buck2
    trunk
    dioxus-cli
    wasmtime
    wabt

    # AI / Python tools (were uv tools)
    claude-code
    pre-commit
    pyrefly
    ty
    vastai
    python3Packages.wandb
    fortls

    # Shell / TUI
    nushell
    yazi
    typst
    tickrs
    dysk
    asciinema
    gitoxide
    jq

    # Build / C / Fortran
    gfortran # also provides gcc/g++
    (lib.setPrio 20 clang) # gfortran wrapper is already lowPrio (10); clang must be lower still or bin/cc conflicts
    lld
    mold
    cmake
    ninja
    gnumake
    pkg-config
    protobuf
    bazel_7
    autoconf
    bison
    flex
    gdb

    # Other languages
    go
    gopls
    go-tools # staticcheck
    ghc
    cabal-install
    stack
    haskell-language-server
    elan # Lean 4
    opam
    dotnet-sdk_8
    jdk17
    nodejs # current LTS (20 is EOL)

    # Science / docs
    pkgsBase.texliveFull # several GB
    anydoc # docs → markdown (replaces pandoc)
    gnuplot
    graphviz
    imagemagick
    ffmpeg
    qemu
    pdfpc
    (lib.lowPrio pkgsBase.cudaPackages.cudatoolkit) # bundles cuda-gdb data files that clash with gdb

    # Nix tooling
    devenv
    nix-output-monitor
    nvd

    # Network
    iperf3
    speedtest-cli

    # Desktop apps
    vscode
    zed-editor
    firefox
    google-chrome
    thunderbird
    slack
    zoom-us
    zulip
    # zotero: nixpkgs build needs an insecure firefox-esr; use `flatpak install flathub org.zotero.Zotero`
    spotify
    gimp
    vlc
    libreoffice
    kdePackages.okular
    xournalpp
    texstudio
    remmina
    dbeaver-bin
    unityhub
    synology-drive-client
  ]);
}
