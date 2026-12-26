import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

/// prints a text with line numbers
Future<void> printText(String name, String text) async {
  final font = pw.Font.courier();
  final lines = <String>[];
  for (final (i, l) in text.split('\n').indexed) {
    // Courier of the PDF knows Latin-1 only
    var rest = String.fromCharCodes(
      l.replaceAll('\t', '    ').codeUnits.map((c) => c < 256 ? c : 0x3F),
    );
    var head = '${i + 1}'.padLeft(4);
    do {
      final n = rest.length > 90 ? 90 : rest.length;
      lines.add('$head  ${rest.substring(0, n)}');
      rest = rest.substring(n);
      head = '    ';
    } while (rest.isNotEmpty);
  }
  final style = pw.TextStyle(font: font, fontSize: 9);
  final doc = pw.Document()
    ..addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        maxPages: 1000,
        header: (_) => pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 10),
          child: pw.Text(name, style: style),
        ),
        footer: (c) => pw.Align(
          alignment: pw.Alignment.centerRight,
          child: pw.Text('${c.pageNumber} / ${c.pagesCount}', style: style),
        ),
        build: (_) => [for (final l in lines) pw.Text(l, style: style)],
      ),
    );
  await Printing.layoutPdf(name: name, onLayout: (_) => doc.save());
}
