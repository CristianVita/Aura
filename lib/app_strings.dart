import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';

import 'l10n/app_localizations.dart';

extension AuraStrings on BuildContext {
  AppLocalizations get appStrings =>
      Localizations.of<AppLocalizations>(this, AppLocalizations) ??
      lookupAppLocalizations(const Locale('ro'));

  String number(num value, {int? digits}) => NumberFormat(
    digits == null ? '0.###' : '0.${'0' * digits}',
    appStrings.localeName,
  ).format(value);

  String dateTime(DateTime value) =>
      DateFormat.yMd(appStrings.localeName).add_Hm().format(value);

  String fileSize(int bytes) {
    const units = ['B', 'KiB', 'MiB', 'GiB', 'TiB'];
    var value = bytes.toDouble();
    var unit = 0;
    while (value >= 1024 && unit < units.length - 1) {
      value /= 1024;
      unit++;
    }
    final size = NumberFormat.decimalPatternDigits(
      locale: appStrings.localeName,
      decimalDigits: unit == 0 ? 0 : 2,
    ).format(value);
    return '$size ${units[unit]}';
  }
}
