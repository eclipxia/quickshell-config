# What /option and /pkg search, read from the system flake.
{ dir }:
let
  flake = builtins.getFlake dir;
  inherit (flake.inputs.nixpkgs) lib;

  text = value:
    let
      result = builtins.tryEval (if builtins.isString value then value else value.text or "");
    in
    if result.success then result.value else "";

  # NixOS and nix-darwin hosts alike
  hosts = (flake.nixosConfigurations or { }) // (flake.darwinConfigurations or { });

  declared = lib.concatLists (
    lib.mapAttrsToList (
      host: system:
      map (option: {
        inherit host;
        inherit (option) name;
        # type, then the description as written, as paragraphs
        description = "${option.type or ""}\n\n${text (option.description or "")}";
      }) (lib.filter (o: o.visible && !o.internal) (lib.optionAttrSetToDocList system.options))
    ) hosts
  );
in
{
  # every option of every host, naming the hosts when not all of them have it
  options = lib.mapAttrsToList (
    name: found:
    let
      names = lib.unique (map (o: o.host) found);
      is = set: names == lib.attrNames (flake.${set} or { });
      only =
        if lib.length names == lib.length (lib.attrNames hosts) then ""
        else if is "nixosConfigurations" then "[NixOS] "
        else if is "darwinConfigurations" then "[macOS] "
        else "[${lib.concatStringsSep ", " names}] ";
    in
    {
      inherit name;
      description = only + (lib.head found).description;
    }
  ) (lib.groupBy (o: o.name) declared);

  # packages of the other inputs; nixpkgs is searched with `nix search`
  inputPackages = lib.concatLists (
    lib.mapAttrsToList (
      input: source:
      lib.mapAttrsToList (name: package: {
        name = "${input}#${name}";
        description = text (package.meta.description or "");
      }) (source.packages.${builtins.currentSystem} or { })
    ) (removeAttrs flake.inputs [ "nixpkgs" ])
  );

  nixpkgs = flake.inputs.nixpkgs.outPath;
}
