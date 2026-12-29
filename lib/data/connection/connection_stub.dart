import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

/// Web: Speicher des Browsers, keine Verschlüsselung.
DatabaseConnection openAppDatabase({String? fileName}) => driftDatabase(
  name: fileName == null
      ? 'mai_doctor_hub'
      : fileName.replaceAll(RegExp(r'\.sqlite$'), ''),
);
