# Fontist with Fontconfig

Fontconfig is software designed to provide fonts to other programs. It is typically used on Linux, but also available on macOS and Windows. Fontconfig is used by LibreOffice, GIMP, and many other programs.

In order to find Fontist fonts, Fontconfig should be updated to include Fontist paths. This can be done with the `--update-fontconfig` option of `install`:

```sh
fontist install --update-fontconfig 'courier prime'
```

Or by calling a special command:

```sh
fontist fontconfig update
```

This will create a configuration file in `~/.config/fontconfig/conf.d/10-fontist.conf`.

To remove it, please use:

```sh
fontist fontconfig remove
```

## Font Substitution Aliases

When an installed formula declares font relationships (`substitutes_for`,
`compatible_with`, `style_of`), `fontist fontconfig update` (and
`fontist install --update-fontconfig`) writes fontconfig `<alias binding="same">`
rules pointing from the family being requested to the related font:

```xml
<alias binding="same">
  <family>Zapf Dingbats</family>
  <accept>
    <family>D050000L</family>
  </accept>
</alias>
```

The config file is rewritten on each update, so aliases follow the formulas
you have installed. Fontist itself never replaces fonts silently.

Inspect relationships with:

```sh
fontist relationships "Zapf Dingbats"
fontist relationships D050000L
fontist relationships "Zapf Dingbats" --json
```

A font declares them in its formula:

```yaml
fonts:
- name: D050000L
  relationships:
    substitutes_for:
    - ITC Zapf Dingbats
    - Zapf Dingbats
```

`substitutes_for` lists families the font can stand in for,
`compatible_with` lists metric-compatible families, and `style_of` names the
family it is a stylistic alternative of.
