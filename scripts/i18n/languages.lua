--[[
  The locale roster -- the ONE place the set of shipped languages is named.

  Before this existed the list was restated in four places: strings.lua's
  LANGUAGES, tools/build_locales.lua's LANGS, the hardcoded
  { "en", "ja", "es", "pt" } in vsav_test_menu_spec.lua, and
  strings_en.lua's menu.choices.LANGUAGE. Adding French meant editing all
  four, and missing one is silent in a different way each time -- a locale
  that never gets generated, a locale the menu cannot select, or a locale
  no spec checks.

  ORDER IS THE SETTING VALUE. training_settings.language is a 1-based index
  into this list (config.lua's `language`), persisted in
  training_settings.json. So a new language is APPENDED, never inserted: a
  settings file written before it existed must still select the language it
  selected then. (Same reasoning as MARGIN_THICK's "Auto" going last.)

  `name` is the English display name shown in the menu's language chooser
  and in the first-run picker. Those are deliberately NOT translated
  per-locale -- a user who cannot read the current language still needs to
  find their own, and the first-run picker draws before any CJK/extended
  glyph work has happened.

  A locale needs, to be complete:
    * an entry here,
    * scripts/i18n/locales/<code>.lua  (translation overrides, partial is
      fine -- build_locales.lua merges over English),
    * scripts/i18n/strings_<code>.lua  (GENERATED; run
      `lua tools/build_locales.lua` from scripts/).
  English is the exception: strings_en.lua is hand-authored and has no
  overrides file. scripts/tests/i18n_locale_spec.lua checks all of that.
]]

return {
	{ code = "en", name = "English" },
	{ code = "ja", name = "Japanese" },
	{ code = "es", name = "Spanish" },
	{ code = "pt", name = "Portuguese" },
	{ code = "fr", name = "French" },
}
