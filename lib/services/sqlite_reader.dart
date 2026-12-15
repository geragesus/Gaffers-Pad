/// Минимальный read-only SQLite-ридер через системный winsqlite3.dll (FFI).
/// Нужен импорту .kitsp (KIT Scenarist хранит проект в SQLite): без новых
/// нативных зависимостей в бандле — библиотека уже есть в Windows 10/11.
/// Только SELECT от вызывающего кода; открытие — READONLY.
library;

import 'dart:ffi' as ffi;
import 'dart:io';

import 'package:ffi/ffi.dart';

typedef _OpenNative = ffi.Int32 Function(
  ffi.Pointer<Utf8>,
  ffi.Pointer<ffi.Pointer<ffi.Opaque>>,
  ffi.Int32,
  ffi.Pointer<Utf8>,
);
typedef _OpenDart = int Function(
  ffi.Pointer<Utf8>,
  ffi.Pointer<ffi.Pointer<ffi.Opaque>>,
  int,
  ffi.Pointer<Utf8>,
);
typedef _PrepareNative = ffi.Int32 Function(
  ffi.Pointer<ffi.Opaque>,
  ffi.Pointer<Utf8>,
  ffi.Int32,
  ffi.Pointer<ffi.Pointer<ffi.Opaque>>,
  ffi.Pointer<ffi.Pointer<Utf8>>,
);
typedef _PrepareDart = int Function(
  ffi.Pointer<ffi.Opaque>,
  ffi.Pointer<Utf8>,
  int,
  ffi.Pointer<ffi.Pointer<ffi.Opaque>>,
  ffi.Pointer<ffi.Pointer<Utf8>>,
);
typedef _StepNative = ffi.Int32 Function(ffi.Pointer<ffi.Opaque>);
typedef _ColumnCountNative = ffi.Int32 Function(ffi.Pointer<ffi.Opaque>);
typedef _ColumnNameNative = ffi.Pointer<Utf8> Function(
    ffi.Pointer<ffi.Opaque>, ffi.Int32);
typedef _ColumnTypeNative = ffi.Int32 Function(
    ffi.Pointer<ffi.Opaque>, ffi.Int32);
typedef _ColumnTextNative = ffi.Pointer<Utf8> Function(
    ffi.Pointer<ffi.Opaque>, ffi.Int32);
typedef _ColumnInt64Native = ffi.Int64 Function(
    ffi.Pointer<ffi.Opaque>, ffi.Int32);
typedef _ColumnDoubleNative = ffi.Double Function(
    ffi.Pointer<ffi.Opaque>, ffi.Int32);
typedef _FinalizeNative = ffi.Int32 Function(ffi.Pointer<ffi.Opaque>);
typedef _CloseNative = ffi.Int32 Function(ffi.Pointer<ffi.Opaque>);
typedef _ErrmsgNative = ffi.Pointer<Utf8> Function(
    ffi.Pointer<ffi.Opaque>);

const _sqliteOk = 0;
const _sqliteRow = 100;
const _sqliteDone = 101;
const _openReadonly = 0x1;

/// Выполнить SELECT и вернуть строки как карты колонка→значение.
class MiniSqlite {
  static List<Map<String, Object?>> queryAll(String path, String sql) {
    if (!Platform.isWindows) {
      throw const FormatException(
          'Чтение SQLite поддерживается только на Windows (winsqlite3.dll).');
    }
    final lib = ffi.DynamicLibrary.open('winsqlite3.dll');
    final open =
        lib.lookupFunction<_OpenNative, _OpenDart>('sqlite3_open_v2');
    final prepare =
        lib.lookupFunction<_PrepareNative, _PrepareDart>('sqlite3_prepare_v2');
    final step = lib.lookupFunction<_StepNative,
        int Function(ffi.Pointer<ffi.Opaque>)>('sqlite3_step');
    final columnCount = lib.lookupFunction<_ColumnCountNative,
        int Function(ffi.Pointer<ffi.Opaque>)>('sqlite3_column_count');
    final columnName = lib.lookupFunction<_ColumnNameNative,
        ffi.Pointer<Utf8> Function(ffi.Pointer<ffi.Opaque>, int)>(
        'sqlite3_column_name');
    final columnType = lib.lookupFunction<_ColumnTypeNative,
        int Function(ffi.Pointer<ffi.Opaque>, int)>('sqlite3_column_type');
    final columnText = lib.lookupFunction<_ColumnTextNative,
        ffi.Pointer<Utf8> Function(ffi.Pointer<ffi.Opaque>, int)>(
        'sqlite3_column_text');
    final columnInt64 = lib.lookupFunction<_ColumnInt64Native,
        int Function(ffi.Pointer<ffi.Opaque>, int)>('sqlite3_column_int64');
    final columnDouble = lib.lookupFunction<_ColumnDoubleNative,
        double Function(ffi.Pointer<ffi.Opaque>, int)>('sqlite3_column_double');
    final finalize = lib.lookupFunction<_FinalizeNative,
        int Function(ffi.Pointer<ffi.Opaque>)>('sqlite3_finalize');
    final close = lib.lookupFunction<_CloseNative,
        int Function(ffi.Pointer<ffi.Opaque>)>('sqlite3_close');
    final errmsg = lib.lookupFunction<_ErrmsgNative,
        ffi.Pointer<Utf8> Function(ffi.Pointer<ffi.Opaque>)>(
        'sqlite3_errmsg');

    final dbPtr = calloc<ffi.Pointer<ffi.Opaque>>();
    final pathUtf8 = path.toNativeUtf8();
    final sqlUtf8 = sql.toNativeUtf8();
    final stmtPtr = calloc<ffi.Pointer<ffi.Opaque>>();
    try {
      String dbError() =>
          dbPtr.value == ffi.nullptr ? '?' : errmsg(dbPtr.value).toDartString();
      if (open(pathUtf8, dbPtr, _openReadonly, ffi.nullptr) != _sqliteOk) {
        throw FormatException('Не удалось открыть SQLite: ${dbError()}');
      }
      final db = dbPtr.value;
      if (prepare(db, sqlUtf8, -1, stmtPtr, ffi.nullptr) != _sqliteOk) {
        throw FormatException('Ошибка SQL: ${errmsg(db).toDartString()}');
      }
      final stmt = stmtPtr.value;
      try {
        final rows = <Map<String, Object?>>[];
        while (true) {
          final rc = step(stmt);
          if (rc == _sqliteDone) break;
          if (rc != _sqliteRow) {
            throw FormatException(
                'Ошибка чтения SQLite: ${errmsg(db).toDartString()}');
          }
          final row = <String, Object?>{};
          final cols = columnCount(stmt);
          for (var c = 0; c < cols; c++) {
            row[columnName(stmt, c).toDartString()] =
                switch (columnType(stmt, c)) {
              1 => columnInt64(stmt, c),
              2 => columnDouble(stmt, c),
              3 => columnText(stmt, c).toDartString(),
              _ => null,
            };
          }
          rows.add(row);
        }
        return rows;
      } finally {
        finalize(stmt);
      }
    } finally {
      if (dbPtr.value != ffi.nullptr) close(dbPtr.value);
      calloc.free(dbPtr);
      calloc.free(stmtPtr);
      calloc.free(pathUtf8);
      calloc.free(sqlUtf8);
    }
  }
}
