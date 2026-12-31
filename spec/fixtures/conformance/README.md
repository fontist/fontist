# Conformance corpus and goldens

A frozen slice of the [`fontist/formulas`](https://github.com/fontist/formulas)
corpus plus the product-kernel goldens every tier must reproduce.

- `formulas/` — 17 formulas copied from the corpus, covering v5 styles,
  font collections, variable fonts and `weight:` declarations:
  - `andale.yml`, `cleartype.yml`, `lato.yml`, `noto_sans_cjk.yml`,
    `roboto_v5.yml`, `source_code_pro.yml`, `work_sans.yml`, `stix.yml`,
    `tex_gyre_chorus.yml` from `spec/examples/formulas` of this repository;
  - `overpass.yml`, `monoid.yml`, `shiasatte_bold.yml`,
    `oradano_mincho_gsrr.yml`, `shippori_mincho.yml`,
    `new_computer_modern.yml`, `cinderella.yml`, `eb_garamond.yml` from
    `fontist/formulas` at `c8440535edb6661252c8bbf6bf05bcb782096581`.
- `goldens.json` — generated from the Ruby reference tier
  (`Fontist::RubyTier`) by `script/generate_conformance_goldens.rb`; the
  keys are ordered and the serialization canonical so the same file can be
  shared with the other language faces.

Regenerate after changing the corpus:

```sh
bundle exec ruby -Ilib script/generate_conformance_goldens.rb
```

The surfaces covered are the fontist-rs product kernel the gem consumes:
`canonical_for`, `pure_weight_name`, `declared_weights_from_yaml`,
`css_faces`, the three-map `build_indexes` result, `file_weight`,
`weights_for`, the manifest locate/select/group contract (`manifest_locate`),
`plan_install`, `FormatSpec` normalization and `parse_instance_coordinates`.
The case inputs live in `spec/support/conformance_corpus.rb`.
