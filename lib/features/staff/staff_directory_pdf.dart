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
import '../../data/models/profile.dart';
import '../super_admin/admin_pdfs.dart';

/// CR-23 – Staff directory (PDF) for Super Admins: Super Admins, Admins
/// grouped by organizer (Clubs A–Z, then Institutes A–Z) and organizers
/// without an Admin. The file is shared through the share sheet and not
/// kept by the app (CR-23.4).
class StaffDirectoryPdf {
  StaffDirectoryPdf._();

  static const footer = 'Confidential — contains personal data. For DIU Pulse administration only.';

  /// CR-26.3.8 – the PDF is made in a background isolate.
  static Future<List<int>> build(List<DirectoryRow> rows, {required String createdBy, DateTime? at}) async {
    final when = at ?? DateTime.now();
    Uint8List? logoBytes;
    try {
      logoBytes = (await rootBundle.load('assets/brand/logo.png')).buffer.asUint8List();
    } catch (_) {
      logoBytes = null;
    }
    return Isolate.run(() => _build(rows, createdBy, when, logoBytes));
  }

  static Future<List<int>> _build(List<DirectoryRow> rows, String createdBy, DateTime when, Uint8List? logoBytes) async {
    final logo = logoBytes == null ? null : pw.MemoryImage(logoBytes);
    final supers = rows.where((r) => r.kind == 'super_admin').toList();
    final admins = rows.where((r) => r.kind == 'admin').toList()
      ..sort((a, b) {
        final t = (a.organizerType?.index ?? 0).compareTo(b.organizerType?.index ?? 0);
        if (t != 0) return t;
        final o = (a.organizerName ?? '').toLowerCase().compareTo((b.organizerName ?? '').toLowerCase());
        return o != 0 ? o : (a.name ?? '').toLowerCase().compareTo((b.name ?? '').toLowerCase());
      });
    final none = rows.where((r) => r.kind == 'no_admin').toList()
      ..sort((a, b) {
        final t = (a.organizerType?.index ?? 0).compareTo(b.organizerType?.index ?? 0);
        return t != 0 ? t : (a.organizerName ?? '').toLowerCase().compareTo((b.organizerName ?? '').toLowerCase());
      });

    final small = const pw.TextStyle(fontSize: 7.5);
    final head = pw.TextStyle(fontSize: 7.5, fontWeight: pw.FontWeight.bold);
    String type(PersonType? t) => t == null ? '' : (t == PersonType.student ? 'Student' : 'Employee');

    pw.Widget table(List<String> headers, List<List<String>> data) => pw.TableHelper.fromTextArray(
          headers: headers,
          data: [
            for (final row in data) [for (final c in row) AdminPdf.safe(c)],
          ],
          headerStyle: head,
          cellStyle: small,
          headerDecoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFFDCF3E4)),
          cellAlignment: pw.Alignment.centerLeft,
          border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.4),
          cellPadding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 2),
        );

    final doc = pw.Document(title: 'DIU Pulse staff directory', author: createdBy);
    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4.landscape,
      margin: const pw.EdgeInsets.fromLTRB(24, 24, 24, 30),
      header: (c) => c.pageNumber > 1
          ? pw.SizedBox()
          : pw.Row(children: [
              if (logo != null) pw.Image(logo, width: 34, height: 34),
              pw.SizedBox(width: 10),
              pw.Expanded(
                child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                  pw.Text('DIU Pulse - Staff directory', style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold)),
                  pw.Text(AdminPdf.safe('Created ${Fmt.dateTime(when)} (Dhaka time) by $createdBy'), style: small),
                ]),
              ),
            ]),
      footer: (c) => pw.Row(children: [
        pw.Expanded(child: pw.Text(AdminPdf.safe(footer), style: pw.TextStyle(fontSize: 7, fontStyle: pw.FontStyle.italic))),
        pw.Text('Page ${c.pageNumber} of ${c.pagesCount}', style: small),
      ]),
      build: (c) => [
        pw.SizedBox(height: 10),
        pw.Text('Super Admins (${supers.length})', style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
        pw.SizedBox(height: 4),
        table(
          ['Sl', 'Name', 'Type', 'ID', 'Department / office', 'Designation', 'Email', 'Mobile', ''],
          [
            for (var i = 0; i < supers.length; i++)
              [
                '${i + 1}',
                supers[i].name ?? '',
                type(supers[i].personType),
                supers[i].idNumber ?? '',
                supers[i].departmentOrOffice ?? '',
                supers[i].designation ?? '',
                supers[i].email ?? '',
                supers[i].mobile ?? '',
                supers[i].isOriginal ? 'Original' : '',
              ],
          ],
        ),
        pw.SizedBox(height: 14),
        pw.Text('Admins (${admins.length})', style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
        for (final org in {for (final a in admins) a.organizerName ?? ''}) ...[
          pw.SizedBox(height: 8),
          pw.Text(AdminPdf.safe('$org · ${admins.firstWhere((a) => a.organizerName == org).organizerType?.label ?? ''}'),
              style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 3),
          table(
            ['Sl', 'Name', 'Type', 'ID', 'Department / office', 'Designation', 'Email', 'Mobile', 'Admin since'],
            [
              for (final (i, a) in admins.where((a) => a.organizerName == org).indexed)
                [
                  '${i + 1}',
                  a.name ?? '',
                  type(a.personType),
                  a.idNumber ?? '',
                  a.departmentOrOffice ?? '',
                  a.designation ?? '',
                  a.email ?? '',
                  a.mobile ?? '',
                  a.adminSince == null ? '' : Fmt.date(a.adminSince!),
                ],
            ],
          ),
        ],
        if (none.isNotEmpty) ...[
          pw.SizedBox(height: 14),
          pw.Text('Organizers without an Admin (${none.length})',
              style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 4),
          pw.Text(AdminPdf.safe(none.map((n) => '${n.organizerName} (${n.organizerType?.label ?? ''})').join(' · ')), style: small),
        ],
      ],
    ));
    return doc.save();
  }

  /// Builds the file in the temporary folder, opens the share sheet and
  /// deletes the file again.
  static Future<void> share(List<DirectoryRow> rows, {required String createdBy}) async {
    final bytes = await build(rows, createdBy: createdBy);
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/DIU Pulse staff directory ${Fmt.stamp(DateTime.now()).replaceAll(':', '-')}.pdf');
    await file.writeAsBytes(bytes, flush: true);
    try {
      await SharePlus.instance.share(ShareParams(
        files: [XFile(file.path, mimeType: 'application/pdf')],
        subject: 'DIU Pulse staff directory',
      ));
    } finally {
      if (await file.exists()) await file.delete();
    }
  }
}
