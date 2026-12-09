// Built into Firefox's own defaults, before syspref.js (which wins on any overlap).
// From Alpine's vendor prefs, minus Widevine (EME is not built here).

// The locale follows LANG.
pref("intl.locale.requested", "");

// System hunspell dictionaries.
pref("spellchecker.dictionary_path", "/usr/share/hunspell");

// Extensions in the app's own folder stay enabled.
pref("extensions.autoDisableScopes", 11);
pref("extensions.shownSelectionUI", true);
