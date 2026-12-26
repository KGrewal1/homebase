# kirpal's personal settings on top of the shared desktop.
{
  imports = [ ./desktop.nix ];

  programs.git = {
    signing = {
      key = "4CD24B8702F76476";
      signByDefault = true;
    };
    settings = {
      user.name = "Kirpal Grewal";
      user.email = "kirpal@outlook.com";
    };
  };
}
