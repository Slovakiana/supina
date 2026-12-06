import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'l10n_cs.dart';

/// Jazyk appky. Texty v kóde sú po slovensky a slúžia ako kľúč;
/// preklad do češtiny je v [csTexts]. Chýbajúci preklad = slovenský text.
enum AppLang {
  sk('Slovenčina'),
  cs('Čeština');

  const AppLang(this.label);
  final String label;

  Locale get locale => Locale(name);
}

/// Aktuálny jazyk. Mení ho [setAppLang]; appka sa potom prekreslí.
AppLang appLang = AppLang.sk;

/// Upozornenie pre appku, že sa jazyk zmenil.
final appLangChanged = ValueNotifier<AppLang>(AppLang.sk);

void setAppLang(AppLang lang) {
  appLang = lang;
  appLangChanged.value = lang;
}

/// Jazyk podľa telefónu: čeština pre český telefón, inak slovenčina.
AppLang langForLocale(Locale? l) =>
    l?.languageCode == 'cs' ? AppLang.cs : AppLang.sk;

/// Preloží text (slovenský text je kľúč).
String tr(String sk) => appLang == AppLang.cs ? (csTexts[sk] ?? sk) : sk;

/// Preloží text so zástupnými symbolmi {0}, {1}… a doplní hodnoty.
String trf(String sk, List<Object?> args) {
  var s = tr(sk);
  for (var i = 0; i < args.length; i++) {
    s = s.replaceAll('{$i}', '${args[i]}');
  }
  return s;
}

/// Jazyk pre formáty dátumu (intl).
String get dateLocale => appLang.name;

const _langKey = 'lang';

/// Načíta zvolený jazyk (alebo jazyk telefónu) pri štarte.
Future<void> loadAppLang(SharedPreferences prefs) async {
  final saved = prefs.getString(_langKey);
  setAppLang(
    AppLang.values.asNameMap()[saved] ??
        langForLocale(WidgetsBinding.instance.platformDispatcher.locale),
  );
}

/// Zvolený jazyk; null = podľa telefónu.
Future<AppLang?> savedAppLang() async {
  final prefs = await SharedPreferences.getInstance();
  return AppLang.values.asNameMap()[prefs.getString(_langKey)];
}

Future<void> saveAppLang(AppLang? lang) async {
  final prefs = await SharedPreferences.getInstance();
  if (lang == null) {
    await prefs.remove(_langKey);
    setAppLang(
      langForLocale(WidgetsBinding.instance.platformDispatcher.locale),
    );
  } else {
    await prefs.setString(_langKey, lang.name);
    setAppLang(lang);
  }
}
