# Apps that skip the 3-day delay and always come from the newest channel.
# Everything else in the home config waits. See "Updates" in
# hosts/neptune/README.md.
#
# To qualify: a large, established project or vendor with its own security
# team or release process, where getting fixes quickly is worth more than
# waiting. Small tools stay delayed even when they are good.
#
# A package here also brings its own newest dependencies (openssl, zlib, ...),
# so every name widens what skips the delay. Top-level nixpkgs names only.
[
  # Browsers and mail: exposed to hostile content, frequent security fixes
  "firefox"
  "thunderbird"
  "google-chrome"

  # Vendor-built apps
  "claude-code"
  "vscode"
  "slack"
  "zoom-us"

  # Network and crypto tools
  "openssh"
  "gnupg"
  "curl"
  "cacert"
  "wget"
  "git"
  "gh"

  # Compilers and language toolchains. Not ghc: haskell-language-server must be
  # built with the identical ghc, so the two have to come from the same set.
  "rustup" # rustc/cargo themselves come from rust-lang.org through this
  "python312"
  "go"
  "gopls"
  "nodejs"
  "jdk17"
  "dotnet-sdk_8"
  "gfortran" # gcc
  "clang"
  "lld"
  "gdb"
  "cmake"
  "gnumake"

  # Open untrusted files, or run untrusted systems
  "libreoffice"
  "ffmpeg"
  "vlc"
  "qemu"
]
