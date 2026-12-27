{ pkgs, ... }:
let
  phone = import ../packages/phone-approval { inherit pkgs; };
in
{
  # Serve reaches only the approval socket. Keep the host network, DNS, SSH
  # and ordinary LAN firewall independent from the private phone connection.
  services.tailscale = {
    enable = true;
    interfaceName = "userspace-networking";
    openFirewall = false;
    useRoutingFeatures = "none";
    disableTaildrop = true;
  };

  environment.systemPackages = [
    phone
    phone.session
    phone.upgrade
    (pkgs.writeShellScriptBin "tide-phone-link" ''
      exec ${pkgs.python3}/bin/python3 -IB ${../packages/phone-approval/link.py}
    '')
  ];
  # Runs inside the existing graphical session so only fixed status data
  # crosses into the verifier. The unlock channel belongs to Tide itself.
  systemd.user.services.tide-phone-monitor = {
    description = "Jeebis Remote desktop status";
    wantedBy = [ "graphical-session.target" ];
    partOf = [ "graphical-session.target" ];
    after = [ "tide-island.service" ];
    unitConfig.ConditionUser = "jeebis";
    serviceConfig = {
      ExecStart = "${phone.monitor}/bin/tide-phone-monitor";
      Restart = "on-failure";
      RestartSec = 4;
      NoNewPrivileges = true;
      LimitCORE = 0;
    };
  };
  users.groups.tide-phone-web = { };
  users.users.tide-phone-web = {
    isSystemUser = true;
    group = "tide-phone-web";
  };
  systemd.tmpfiles.rules = [ "d /run/tide-phone 0755 root root -" ];

  # The HTTPS proxy alone opens this socket. The HTTP worker receives its
  # already open descriptor and cannot read enrollment records or run sudo.
  systemd.sockets.tide-phone-web = {
    wantedBy = [ "sockets.target" ];
    socketConfig = {
      ListenStream = "/run/tide-phone/serve.sock";
      SocketMode = "0600";
      DirectoryMode = "0755";
      RemoveOnStop = true;
    };
  };
  systemd.services.tide-phone-web = {
    requires = [ "tide-phone-web.socket" ];
    after = [ "tide-phone-web.socket" ];
    serviceConfig = {
      ExecStart = "${phone.web}/bin/tide-phone-web";
      User = "tide-phone-web";
      Group = "tide-phone-web";
      NoNewPrivileges = true;
      ProtectSystem = "strict";
      ProtectHome = true;
      ProtectKernelTunables = true;
      ProtectControlGroups = true;
      ProtectKernelModules = true;
      PrivateTmp = true;
      PrivateDevices = true;
      RestrictAddressFamilies = [ "AF_UNIX" ];
      RestrictSUIDSGID = true;
      RestrictNamespaces = true;
      LockPersonality = true;
      CapabilityBoundingSet = "";
      MemoryMax = "128M";
      LimitCORE = 0;
      Restart = "on-failure";
    };
  };
  # Web Push has no approval authority. Only the root verifier can contact
  # this socket. The worker has its own VAPID key and no access to passkeys.
  systemd.sockets.tide-phone-push = {
    wantedBy = [ "sockets.target" ];
    socketConfig = {
      ListenStream = "/run/tide-phone/push.sock";
      SocketMode = "0600";
      DirectoryMode = "0755";
      RemoveOnStop = true;
    };
  };
  systemd.services.tide-phone-push = {
    requires = [ "tide-phone-push.socket" ];
    after = [ "tide-phone-push.socket" ];
    environment.SSL_CERT_FILE = "${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt";
    serviceConfig = {
      ExecStart = "${phone.push}/bin/tide-phone-push";
      DynamicUser = true;
      StateDirectory = "tide-phone-push";
      StateDirectoryMode = "0700";
      UMask = "0077";
      NoNewPrivileges = true;
      ProtectSystem = "strict";
      ProtectHome = true;
      PrivateDevices = true;
      PrivateTmp = true;
      ProtectKernelTunables = true;
      ProtectControlGroups = true;
      ProtectKernelModules = true;
      RestrictAddressFamilies = [
        "AF_UNIX"
        "AF_INET"
        "AF_INET6"
      ];
      RestrictSUIDSGID = true;
      RestrictNamespaces = true;
      LockPersonality = true;
      CapabilityBoundingSet = "";
      MemoryMax = "128M";
      LimitCORE = 0;
      Restart = "on-failure";
    };
  };
  # Queue a separate job after daemon-reload. Stopping the verifier during
  # its own switch would terminate the process responsible for syncing the lock.
  systemd.services.tide-phone-refresh = {
    after = [ "nixos-rebuild-switch-to-configuration.service" ];
    path = [
      phone
      pkgs.coreutils
      pkgs.systemd
      pkgs.util-linux
    ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${pkgs.bash}/bin/bash ${../packages/phone-approval/refresh.sh}";
      TimeoutStartSec = "15min";
      NoNewPrivileges = true;
      ProtectSystem = "strict";
      ProtectHome = true;
      PrivateTmp = true;
      RestrictAddressFamilies = [ "AF_UNIX" ];
    };
  };
  # Local requests are authenticated with SO_PEERCRED. No public TCP port,
  # user-writable launch scripts, sudoers exceptions or PAM changes.
  systemd.services.tide-phone-gate = {
    reloadIfChanged = true;
    wantedBy = [ "multi-user.target" ];
    after = [
      "tailscaled.service"
      "systemd-tmpfiles-setup.service"
    ];
    path = [
      pkgs.acl
      pkgs.nix
      pkgs.systemd
      pkgs.coreutils
    ];
    serviceConfig = {
      ExecStart = "${phone.gate}/bin/tide-phone-gate";
      ExecReload = "${pkgs.systemd}/bin/systemctl --no-block start tide-phone-refresh.service";
      StateDirectory = "tide-phone";
      StateDirectoryMode = "0700";
      WorkingDirectory = "/";
      UMask = "0077";
      LimitCORE = 0;
      Restart = "on-failure";
      RestartSec = 2;
    };
  };
}
