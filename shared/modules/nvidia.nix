{
  pkgs,
  config,
  ...
}:
{
  services.xserver.videoDrivers = [ "nvidia" ];

  environment.systemPackages = with pkgs; [
    vulkan-loader
    vulkan-validation-layers
    vulkan-tools
  ];

  environment.variables = {
    GBM_BACKEND = "nvidia-drm";
    LIBVA_DRIVER_NAME = "nvidia";
    VDPAU_DRIVER="nvidia";
    __GLX_VENDOR_LIBRARY_NAME = "nvidia";
    __GL_GSYNC_ALLOWED = "1";
    __GL_VRR_ALLOWED = "1";
    # GLFW/LWJGL (e.g. Minecraft via launchers) dlopen the GL dispatch
    # libraries at runtime. NixOS keeps them out of global loader paths —
    # /run/opengl-driver/lib only holds vendor libs — so unpatched
    # dlopens fail with "Failed to load GLX" (nixpkgs#267463). Expose
    # libglvnd's dispatchers plus the vendor dir system-wide.
    LD_LIBRARY_PATH = "/run/opengl-driver/lib:${pkgs.libglvnd}/lib";
  };

  #nixpkgs.config.cudaSupport = true;

  hardware = {
    nvidia = {
      modesetting.enable = true;
      powerManagement.enable = true; # Disable if issues with sleep/suspend
      package = config.boot.kernelPackages.nvidiaPackages.latest;
      nvidiaSettings = true;
      open = true;
    };

    graphics = {
      enable = true;
      #driSupport = true;
      enable32Bit = true;
      extraPackages = with pkgs; [
        nvidia-vaapi-driver
        libvdpau-va-gl
        libva-vdpau-driver
      ];
    };
  };
}
