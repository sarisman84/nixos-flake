{
  appimageTools,
  fetchurl,
  lib,
}: let
  pname = "exiled-exchange-2";
  version = "1.0.104";
  src = fetchurl {
    url = "https://github.com/Kvan7/Exiled-Exchange-2/releases/download/v${version}/Exiled-Exchange-2-${version}.AppImage";
    hash = "sha256-P6Rr0jtXna3up4A0bQtVuJwF6jMqozMjUKo0ULJ7eZY=";
  };
  contents = appimageTools.extract {inherit pname version src;};
in
  appimageTools.wrapType2 {
    inherit pname version src;

    # The native overlay and hotkey modules use X11, including under XWayland.
    extraInstallCommands = ''
      install -Dm644 ${contents}/${pname}.desktop "$out/share/applications/${pname}.desktop"
      substituteInPlace "$out/share/applications/${pname}.desktop" \
        --replace-fail 'Exec=AppRun' 'Exec=${pname} --ozone-platform=x11'
      cp -r ${contents}/usr/share/icons "$out/share/"
    '';

    meta = {
      description = "Price-checking overlay for Path of Exile 2";
      homepage = "https://github.com/Kvan7/Exiled-Exchange-2";
      license = lib.licenses.mit;
      mainProgram = pname;
      platforms = ["x86_64-linux"];
      maintainers = [];
    };
  }
