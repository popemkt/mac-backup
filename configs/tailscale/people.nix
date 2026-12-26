# The tailnet's people: the one place a person's Tailscale identity is
# edited (my.stacks.vpn.people, modules/stacks/vpn/default.nix). Each is a
# login, as configs/tailscale/policy.hujson spells it, and the tags whose
# devices are that person's: Tailscale sends no login for a tagged device,
# so the identity proxy (modules/stacks/vpn/identity-proxy) names it by its
# tag. A tag is one person's at most, and so is a login.
#
# Add a person: an entry here, then name them where they get access (for
# example my.stacks.kb.shared.people) and in that Service's policy grant,
# which scripts/check-tailscale-policy.sh checks against this table. Add a
# tag: list it under its person, tag the device in the admin console, and add
# the tag to the grants of the Services that person uses.
{
  popemkt = {
    login = "hoangng71299@gmail.com";
    # popemkt's Macs.
    tags = [ "tag:personal-device" ];
  };
  bytetum = {
    login = "bytetum@github";
    tags = [ ];
  };
}
