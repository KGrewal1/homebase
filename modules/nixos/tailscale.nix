# Tailscale. Identity lives in /var/lib/tailscale/tailscaled.state.
# Either restore that file from the old install, or log in fresh once with
#   sudo tailscale up --ssh --advertise-tags=tag:prod
# See hosts/neptune/README.md.
{ config, ... }:
{
  services.tailscale = {
    enable = true;
    useRoutingFeatures = "client"; # use exit nodes / subnet routes
    # extraSetFlags is passed to `tailscale set`, which accepts ONLY a subset
    # of `tailscale up`'s flags. --advertise-tags is up-only: putting it here
    # makes tailscaled-set.service exit 2/INVALIDARGUMENT and fails the whole
    # activation. It also isn't needed — the tag is recorded in
    # /var/lib/tailscale/tailscaled.state and survives restarts and rebuilds.
    #
    # Set the tag once, at login (see the header comment above). tag:prod makes
    # the node tailnet-owned rather than user-owned, which disables key expiry,
    # but also means autogroup:self SSH rules stop matching — the policy file
    # needs an ssh rule with dst: ["tag:prod"] or Tailscale SSH here breaks.
    extraSetFlags = [ "--ssh" ];
  };

  # MagicDNS works best with systemd-resolved
  services.resolved.enable = true;

  networking.firewall = {
    enable = true;
    trustedInterfaces = [ "tailscale0" ];
    allowedUDPPorts = [ config.services.tailscale.port ];
  };
}
