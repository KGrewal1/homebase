# Hardware for neptune: MSI MS-7D25, i7-12700K, RTX 3070 Ti (3x DisplayPort),
# Intel I225-V ethernet, Intel CNVi wifi. Filesystems come from disko.nix.
#
# After installing, compare with `nixos-generate-config --show-hardware-config`
# and copy across anything missing here.
{ inputs, config, lib, ... }:
{
  imports = [
    inputs.nixos-hardware.nixosModules.common-cpu-intel-cpu-only
    inputs.nixos-hardware.nixosModules.common-pc
    inputs.nixos-hardware.nixosModules.common-pc-ssd
  ];

  boot.initrd.availableKernelModules = [ "nvme" "xhci_pci" "ahci" "usbhid" "usb_storage" "sd_mod" ];
  # nct6687: the MSI board's sensor chip (fans/temps in `sensors`); out-of-tree driver
  boot.kernelModules = [ "kvm-intel" "nct6687" ];
  boot.extraModulePackages = [ config.boot.kernelPackages.nct6687d ];

  # WD SN770s drop off the bus when they enter deep power-saving states
  # ("nvme nvme0: controller is down; will reset: CSTS=0xffffffff").
  # Disable NVMe APST and PCIe ASPM so the drive never goes to sleep —
  # negligible power cost on a desktop. The same two params must be typed
  # at the installer's boot menu too (see README step 3).
  boot.kernelParams = [
    "nvme_core.default_ps_max_latency_us=0"
    "pcie_aspm=off"
  ];

  hardware.enableRedistributableFirmware = true;
  hardware.cpu.intel.updateMicrocode = true;
  nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux";

  # Num Lock clearing itself after every keystroke is NOT a hardware quirk —
  # it is an upstream cosmic-comp bug, so nothing is configured for it here.
  # fcitx5's zwp_virtual_keyboard writes an absolute modifier mask (numlock
  # off) into the seat's locked modifiers on each key event, and cosmic-comp
  # applies it. Affects Caps Lock the same way. See:
  #   https://github.com/pop-os/cosmic-epoch/issues/3966
  #   https://github.com/Smithay/smithay/issues/2221
  #   https://github.com/pop-os/cosmic-comp/issues/2959  (VK rework; the fix)
  # Workaround until that lands: don't run an IME, i.e. drop
  # i18n.inputMethod in hosts/neptune/default.nix.

  # Toshiba 5 TB HDD (NTFS). Good place for bulky scratch/output.
  fileSystems."/mnt/toshiba" = {
    device = "/dev/disk/by-label/ToshHDD";
    fsType = "ntfs3";
    options = [ "uid=1000" "gid=100" "umask=0077" "nofail" "noatime" "x-systemd.automount" ];
  };
}
