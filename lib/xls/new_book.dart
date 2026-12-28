/// An empty Excel file.
library;

import 'dart:convert';
import 'dart:typed_data';

import '../backend/archive.dart';

const _head = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n';
const _main = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
const _office =
    'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
const _package = 'http://schemas.openxmlformats.org/package/2006';
const _type = 'application/vnd.openxmlformats-officedocument.spreadsheetml';

Uint8List newWorkbook(List<String> sheets) {
  const escape = HtmlEscape(HtmlEscapeMode.attribute);
  final n = sheets.length;
  final parts = {
    '[Content_Types].xml':
        '<Types xmlns="$_package/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/xl/workbook.xml" ContentType="$_type.sheet.main+xml"/>'
        '<Override PartName="/xl/styles.xml" ContentType="$_type.styles+xml"/>'
        '<Override PartName="/xl/sharedStrings.xml" ContentType="$_type.sharedStrings+xml"/>'
        '${[for (var i = 1; i <= n; i++) '<Override PartName="/xl/worksheets/sheet$i.xml" ContentType="$_type.worksheet+xml"/>'].join()}'
        '</Types>',
    '_rels/.rels':
        '<Relationships xmlns="$_package/relationships">'
        '<Relationship Id="rId1" Type="$_office/officeDocument" Target="xl/workbook.xml"/></Relationships>',
    'xl/workbook.xml':
        '<workbook xmlns="$_main" xmlns:r="$_office"><sheets>'
        '${[for (final (i, name) in sheets.indexed) '<sheet name="${escape.convert(name)}" sheetId="${i + 1}" r:id="rId${i + 1}"/>'].join()}'
        '</sheets></workbook>',
    'xl/_rels/workbook.xml.rels':
        '<Relationships xmlns="$_package/relationships">'
        '${[for (var i = 1; i <= n; i++) '<Relationship Id="rId$i" Type="$_office/worksheet" Target="worksheets/sheet$i.xml"/>'].join()}'
        '<Relationship Id="rId${n + 1}" Type="$_office/styles" Target="styles.xml"/>'
        '<Relationship Id="rId${n + 2}" Type="$_office/sharedStrings" Target="sharedStrings.xml"/></Relationships>',
    'xl/styles.xml':
        '<styleSheet xmlns="$_main"><fonts count="1"><font><sz val="11"/><name val="Calibri"/><family val="2"/></font></fonts>'
        '<fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills>'
        '<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>'
        '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
        '<cellXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/></cellXfs>'
        '<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>',
    'xl/sharedStrings.xml': '<sst xmlns="$_main" count="0" uniqueCount="0"/>',
    for (var i = 1; i <= n; i++)
      'xl/worksheets/sheet$i.xml':
          '<worksheet xmlns="$_main"><sheetData/></worksheet>',
  };
  return zip({
    for (final e in parts.entries) e.key: utf8.encode('$_head${e.value}'),
  });
}
