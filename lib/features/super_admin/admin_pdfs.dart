import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import '../../core/utils/formatters.dart';
import '../../data/models/admin.dart';
import '../../data/models/engagement.dart';

/// Shared by the PDFs of the Super Admin (CR-05.4 monthly report, CR-05.6
/// Activity Log export, CR-23 staff directory): the file is built in a
/// background isolate (CR-26.3.8), written to the temporary folder, shared
/// through the share sheet and deleted again.
class AdminPdf {
  AdminPdf._();

  /// The PDF's built-in fonts cover Latin-1 only: common other signs are
  /// written out, anything else becomes "?" (never a broken box).
  static String safe(String text) {
    final t = text
        .replaceAll('★', ' stars')
        .replaceAll('—', '-')
        .replaceAll('–', '-')
        .replaceAll('“', '"')
        .replaceAll('”', '"')
        .replaceAll('‘', "'")
        .replaceAll('’', "'")
        .replaceAll('…', '...')
        .replaceAll('→', '->')
        .replaceAll('•', '-');
    return String.fromCharCodes(t.runes.map((r) => r <= 0xFF ? r : 0x3F));
  }

  static Future<Uint8List?> logo() async {
    try {
      return (await rootBundle.load('assets/brand/logo.png')).buffer.asUint8List();
    } catch (_) {
      return null;
    }
  }

  static Future<void> share(List<int> bytes, {required String fileName, required String subject}) async {
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/$fileName.pdf');
    await file.writeAsBytes(bytes, flush: true);
    try {
      await SharePlus.instance.share(ShareParams(files: [XFile(file.path, mimeType: 'application/pdf')], subject: subject));
    } finally {
      if (await file.exists()) await file.delete();
    }
  }

  static pw.Widget header(Uint8List? logo, String title, String line) => pw.Row(children: [
        if (logo != null) pw.Image(pw.MemoryImage(logo), width: 34, height: 34),
        pw.SizedBox(width: 10),
        pw.Expanded(
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Text(safe(title), style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold)),
            pw.Text(safe(line), style: const pw.TextStyle(fontSize: 8)),
          ]),
        ),
      ]);

  static pw.Widget table(List<String> headers, List<List<String>> data) => pw.TableHelper.fromTextArray(
        headers: [for (final h in headers) safe(h)],
        data: [
          for (final row in data) [for (final c in row) safe(c)],
        ],
        headerStyle: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold),
        cellStyle: const pw.TextStyle(fontSize: 8),
        headerDecoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFFDCF3E4)),
        cellAlignment: pw.Alignment.centerLeft,
        border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.4),
        cellPadding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 2),
      );

  static pw.Widget section(String text) => pw.Padding(
        padding: const pw.EdgeInsets.only(top: 12, bottom: 4),
        child: pw.Text(safe(text), style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
      );
}

/// CR-05.4 – the monthly activity report: events published, cancelled and
/// postponed; per category and organizer; the average rating; reports and
/// how they were handled; organizer messages and announcements. No
/// Interested total (your decision D-1.1-5) and no personal data except the
/// name of the Super Admin who created it (CR-05.4.3).
class MonthlyReportPdf {
  MonthlyReportPdf._();

  static Future<List<int>> build(MonthlyReport r, {required String createdBy, DateTime? at}) async {
    final logo = await AdminPdf.logo();
    final when = at ?? DateTime.now();
    return Isolate.run(() => _build(r, createdBy, when, logo));
  }

  static Future<List<int>> _build(MonthlyReport r, String createdBy, DateTime when, Uint8List? logo) async {
    final month = Fmt.monthYear(r.month);
    final doc = pw.Document(title: 'DIU Pulse monthly report $month', author: AdminPdf.safe(createdBy));
    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(32, 28, 32, 32),
      header: (c) => c.pageNumber > 1
          ? pw.SizedBox()
          : AdminPdf.header(logo, 'DIU Pulse — Monthly activity report · $month',
              'Created ${Fmt.dateTime(when)} (Dhaka time) by $createdBy'),
      footer: (c) => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text('Page ${c.pageNumber} of ${c.pagesCount}', style: const pw.TextStyle(fontSize: 8)),
      ),
      build: (c) => [
        AdminPdf.section('Events'),
        AdminPdf.table(['Published', 'Cancelled', 'Postponed'], [
          ['${r.published}', '${r.cancelled}', '${r.postponed}'],
        ]),
        AdminPdf.section('Average rating'),
        pw.Text(AdminPdf.safe(r.averageRating), style: const pw.TextStyle(fontSize: 10)),
        AdminPdf.section('Reports received and how they were handled'),
        AdminPdf.table(['Received', 'Closed (resolved)', 'Dismissed', 'Unpublished', 'Other (event ended first)'], [
          ['${r.reports}', '${r.reportsClosed}', '${r.reportsDismissed}', '${r.reportsUnpublished}', '${r.reportsOther}'],
        ]),
        AdminPdf.section('Messages'),
        AdminPdf.table(['Organizer messages', 'Announcements'], [
          ['${r.messages}', '${r.announcements}'],
        ]),
        AdminPdf.section('Events published per category'),
        if (r.byCategory.isEmpty)
          pw.Text('No events published this month.', style: const pw.TextStyle(fontSize: 9))
        else
          AdminPdf.table(['Category', 'Published'], [
            for (final c in r.byCategory) [c.name, '${c.published}'],
          ]),
        AdminPdf.section('Per organizer'),
        if (r.byOrganizer.isEmpty)
          pw.Text('No organizer activity this month.', style: const pw.TextStyle(fontSize: 9))
        else
          AdminPdf.table(['Organizer', 'Published', 'Cancelled', 'Postponed', 'Rating'], [
            for (final o in r.byOrganizer) [o.name, '${o.published}', '${o.cancelled}', '${o.postponed}', o.rating],
          ]),
        pw.SizedBox(height: 14),
        pw.Text(
          'Numbers come from monthly counts kept without names or IDs; events themselves are deleted 24 hours after they end.',
          style: pw.TextStyle(fontSize: 7.5, fontStyle: pw.FontStyle.italic),
        ),
      ],
    ));
    return doc.save();
  }

  static Future<void> share(MonthlyReport r, {required String createdBy}) async {
    final bytes = await build(r, createdBy: createdBy);
    final name = 'DIU Pulse report ${Fmt.monthYear(r.month)}';
    await AdminPdf.share(bytes, fileName: name, subject: name);
  }
}

/// CR-05.6.2 – the filtered Activity Log as a PDF.
class ActivityLogPdf {
  ActivityLogPdf._();

  static const footer = 'Confidential — contains names of staff. For DIU Pulse administration only.';

  static Future<List<int>> build(List<ActivityEntry> rows, String filters, {required String createdBy, DateTime? at}) async {
    final logo = await AdminPdf.logo();
    final when = at ?? DateTime.now();
    final lines = [for (final e in rows) (Fmt.dateTime(e.createdAt), e.actorName ?? 'System', ActivityType.of(e.action).label, e.sentence)];
    return Isolate.run(() => _build(lines, filters, createdBy, when, logo));
  }

  static Future<List<int>> _build(
      List<(String, String, String, String)> lines, String filters, String createdBy, DateTime when, Uint8List? logo) async {
    final doc = pw.Document(title: 'DIU Pulse Activity Log', author: AdminPdf.safe(createdBy));
    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4.landscape,
      margin: const pw.EdgeInsets.fromLTRB(24, 24, 24, 30),
      header: (c) => c.pageNumber > 1
          ? pw.SizedBox()
          : AdminPdf.header(logo, 'DIU Pulse — Activity Log',
              'Created ${Fmt.dateTime(when)} (Dhaka time) by $createdBy · ${lines.length} entries · Filters: $filters'),
      footer: (c) => pw.Row(children: [
        pw.Expanded(child: pw.Text(AdminPdf.safe(footer), style: pw.TextStyle(fontSize: 7, fontStyle: pw.FontStyle.italic))),
        pw.Text('Page ${c.pageNumber} of ${c.pagesCount}', style: const pw.TextStyle(fontSize: 7.5)),
      ]),
      build: (c) => [
        pw.SizedBox(height: 10),
        AdminPdf.table(['When', 'Who', 'Type', 'What'], [
          for (final l in lines) [l.$1, l.$2, l.$3, l.$4],
        ]),
      ],
    ));
    return doc.save();
  }

  static Future<void> share(List<ActivityEntry> rows, String filters, {required String createdBy}) async {
    final bytes = await build(rows, filters, createdBy: createdBy);
    await AdminPdf.share(bytes,
        fileName: 'DIU Pulse activity log ${Fmt.stamp(DateTime.now()).replaceAll(':', '-')}', subject: 'DIU Pulse Activity Log');
  }
}
