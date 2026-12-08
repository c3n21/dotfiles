{
  config,
  lib,
  pkgs,
  inputs,
  ...
}:

let
  user = "zhifan";
  pciIds = [
    "10de:1c03"
    "10de:10f1"
  ];
  labHost = {
    boot.kernelParams = [
      "intel_iommu=on"
      "iommu=pt"
      "vfio-pci.ids=${lib.concatStringsSep "," pciIds}"
    ];
    # Claim both functions in the initrd, before nouveau/snd_hda_intel can.
    boot.initrd.kernelModules = [
      "vfio_pci"
      "vfio"
      "vfio_iommu_type1"
    ];
    boot.extraModprobeConfig = ''
      softdep snd_hda_intel pre: vfio-pci
    '';
    boot.blacklistedKernelModules = [ "nouveau" ];

    users.groups.gp106lab = { };
    users.users.${user}.extraGroups = [
      "gp106lab"
      "kvm"
    ];
    services.udev.extraRules = ''
      SUBSYSTEM=="vfio", KERNEL=="[0-9]*", GROUP="gp106lab", MODE="0660"
    '';
    # VFIO pins all guest RAM.
    security.pam.loginLimits = [
      {
        domain = "zhifan";
        type = "-";
        item = "memlock";
        value = "unlimited";
      }
    ];
    systemd.services."user@".serviceConfig.LimitMEMLOCK = "infinity";
  };
in
{
  imports = [
    inputs.microvm.nixosModules.host
    ./microvm/finance

    ./disko.nix

    ../common/distributed-builds.nix
    ../common/fish.nix
    ../common/editor.nix
    ../common/nix.nix

    ../preset/desktop.nix

    ../services/tailscale.nix

    ../modules/niri.nix
    ../modules/zswap.nix

    ../modules/kdeconnect.nix
    ../modules/lan-mouse.nix
  ];
  # TODO: create a nix module to enable this based on the firewall used
  programs.kdeconnect.enable = true;

  specialisation.gp106-vfio-lab.configuration = lib.mkMerge [
    { system.nixos.tags = [ "gp106-vfio-lab" ]; }
    labHost
  ];

  # Configure the remote builder
  programs.ssh.extraConfig =
    # sshconfig
    ''
      Host thinkcentre.private.headscale.com
        HostName thinkcentre.private.headscale.com
        User remotebuilder
        IdentityFile /root/.ssh/remotebuilder.thinkcentre.private.headscale.com
        IdentitiesOnly yes

      Host kenjy.home.arpa
        HostName kenjy.home.arpa
        User zhifan
        IdentityFile /root/.ssh/kenjy
        IdentitiesOnly yes
    '';

  hardware.facter.reportPath = ./facter.json;
  networking = {
    hostName = "ciel";
    networkmanager.enable = true;
  };

  time.timeZone = "Europe/Rome";

  i18n.defaultLocale = "en_US.UTF-8";

  # TODO: refactor this
  security.pki = {
    installCACerts = true;
    certificates = [
      ''
        -----BEGIN CERTIFICATE-----
        MIIBcjCCARigAwIBAgIRAKrMwfIuq4rrPBBWvzfSSj8wCgYIKoZIzj0EAwIwFzEV
        MBMGA1UEAxMMQ2xhbiBSb290IENBMB4XDTI2MDQwNjA1MTkwMloXDTI3MDQwNjE3
        MTkwMlowFzEVMBMGA1UEAxMMQ2xhbiBSb290IENBMFkwEwYHKoZIzj0CAQYIKoZI
        zj0DAQcDQgAEbtr+thTdJilW38QpSpiaWv9X4+w/jeaOmgNfAG7s5LrdAFUq2+jm
        Niq22nmXb+NbDZPQp/EGyp4jy/fT2t4chKNFMEMwDgYDVR0PAQH/BAQDAgEGMBIG
        A1UdEwEB/wQIMAYBAf8CAQEwHQYDVR0OBBYEFMABVv9Q4mFCbpBXUqqAu39p5eSm
        MAoGCCqGSM49BAMCA0gAMEUCIQDIPqw83BZbLhPu0ETd3BY844/kEw7v/5PVqZ92
        LDnJyQIgdXKxeIgHTWk2KiDcqkPef8LOJGBdXAWfYAfW0LXAlaE=
        -----END CERTIFICATE-----
      ''
    ];
  };

  boot = {
    loader = {
      limine = {
        enable = true;
        extraEntries = ''
          /Windows
          protocol: efi_boot_entry
          entry: Windows Boot Manager
        '';
        secureBoot = {
          enable = true;
        };
      };

      efi.canTouchEfiVariables = true;
    };

    # Btrfs support is normally available automatically, but declaring it
    # makes the installation requirement explicit.
    supportedFilesystems = [ "btrfs" ];

    # Generic modules useful for SATA/AHCI systems.
    initrd.availableKernelModules = [
      "ahci"
      "xhci_pci"
      "usbhid"
      "sd_mod"
    ];

    kernelModules = [ "kvm-intel" ];

    kernelPackages = pkgs.linuxKernel.packages.linux_zen;
  };

  hardware = {
    cpu.intel.updateMicrocode = lib.mkDefault config.hardware.enableRedistributableFirmware;

    enableRedistributableFirmware = true;
  };

  # Issue TRIM periodically for the SATA SSD.
  services.fstrim = {
    enable = true;
    interval = "weekly";
  };

  services.openssh = {
    enable = true;

    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "prohibit-password";
    };
  };

  security.sudo.wheelNeedsPassword = true;

  nix = {
    settings = {
      builders-use-substitutes = true;
      # Prefer remote builders
      max-jobs = 1;
      experimental-features = [
        "nix-command"
        "flakes"
      ];

      auto-optimise-store = true;
    };

    gc = {
      automatic = true;
      dates = "weekly";
    };
  };

  environment.systemPackages = with pkgs; [
    btrfs-progs
    smartmontools
  ];

  system.stateVersion = "26.05";
}
