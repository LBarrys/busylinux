// Built into Firefox's own defaults, before syspref.js (which wins on any overlap).
// From Alpine's vendor prefs, minus Widevine (EME is not built here).

// The locale follows LANG.
pref("intl.locale.requested", "");

// System hunspell dictionaries.
pref("spellchecker.dictionary_path", "/usr/share/hunspell");

// Extensions in the app's own folder stay enabled.
pref("extensions.autoDisableScopes", 11);
pref("extensions.shownSelectionUI", true);

// No plugins downloaded from Mozilla or Cisco (Widevine, OpenH264); EME and WebRTC are not built.
pref("media.gmp-provider.enabled", false);
pref("media.gmp-gmpopenh264.enabled", false);

// LibreWolf's rs-blocker.patch: remote settings only fetches these collections,
// and only reads these others from the copies shipped with Firefox. Its lists.
pref("librewolf.services.settings.allowedCollections", "security-state/*,main/content-classifier-lists,main/change-password-urls,main/webcompat-interventions,main/addons-data-leak-blocker-domains,main/vpn-serverlist,main/fxrelay-denylist,main/translations-models-v2,main/translations-wasm-v2,main/mfcdm-origins-list,main/url-classifier-exceptions,main/fxrelay-allowlist,main/ml-model-allow-deny-list,main/third-party-cookie-blocking-exempt-urls,main/backup-common-passwords-list,main/bounce-tracking-protection-exceptions,main/fingerprinting-protection-overrides,main/translations-models,main/translations-wasm,main/password-rules,main/websites-with-shared-credential-backends,main/password-recipes,main/partitioning-exempt-urls,blocklists/addons-bloomfilters,main/tracking-protection-lists,main/anti-tracking-url-decoration,main/hijack-blocklists,main/fxmonitor-breaches,main/language-dictionaries,blocklists/gfx,blocklists/addons,blocklists/plugins");
pref("librewolf.services.settings.allowedCollectionsFromDump", "main/moz-essential-domain-fallbacks,main/url-parser-default-unknown-schemes-interventions,main/urlbar-persisted-search-terms,main/newtab-wallpapers-v2,main/newtab-wallpapers,main/devtools-devices,main/devtools-compatibility-browsers,main/ms-images,main/tippytop,main/search-config-icons,main/search-config-v2");

// File dialogs through xdg-desktop-portal-gtk, started by dwl's autostart
// (Firefox only uses the portal by default inside Flatpak).
pref("widget.use-xdg-desktop-portal.file-picker", 1);
