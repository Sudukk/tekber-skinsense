import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_email_sender/flutter_email_sender.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import '../logic.dart';
import '../services.dart';
import '../theme.dart';
import '../widgets.dart';

const _itemsPerPage = 3;
final _dateFormat = DateFormat("d MMMM y 'pukul' HH.mm", 'id_ID');

String _formatExaminationDate(Object? timestamp) {
  final date = DateTime.tryParse(timestamp?.toString() ?? '');
  return date == null ? 'Tanggal tidak tersedia' : _dateFormat.format(date.toLocal());
}

Color _toneColor(DiagnosisTone tone) => switch (tone) {
      DiagnosisTone.safe => AppColors.teal,
      DiagnosisTone.danger => AppColors.danger,
      DiagnosisTone.neutral => AppColors.warning,
    };

Color _toneWash(DiagnosisTone tone) => switch (tone) {
      DiagnosisTone.safe => AppColors.tealWash,
      DiagnosisTone.danger => AppColors.dangerWash,
      DiagnosisTone.neutral => AppColors.warningWash,
    };

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});
  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  int _page = 1;
  List<Map<String, dynamic>> _items = [];
  int _total = 0;
  bool _loading = true;
  String? _error;
  int _requestId = 0;
  bool _selecting = false;
  bool _deleting = false;
  final _selected = <String>{};

  int get _totalPages => (_total / _itemsPerPage).ceil();

  @override
  void initState() {
    super.initState();
    _fetch(1);
  }

  Future<void> _fetch(int page, {bool refresh = false}) async {
    final requestId = ++_requestId;
    if (!refresh) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final response = await getCurrentUserScanHistory(page: page, pageSize: _itemsPerPage);
      if (!mounted || requestId != _requestId) return;
      final lastPage = math.max((response.count / _itemsPerPage).ceil(), 1);
      if (page > lastPage) return await _fetch(lastPage);
      setState(() {
        _page = page;
        _total = response.count;
        _items = response.scans;
        _error = null;
        _loading = false;
      });
    } catch (failure) {
      debugPrint('Gagal memuat data pemeriksaan: $failure');
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _items = [];
        _total = 0;
        _error = getSafeErrorMessage(
            failure, 'Riwayat pemeriksaan gagal dimuat. Periksa koneksi internet lalu coba lagi.');
        _loading = false;
      });
    }
  }

  void _toggleSelecting() => setState(() {
        _selecting = !_selecting;
        _selected.clear();
      });

  Future<void> _delete({required bool all}) async {
    final count = all ? _total : _selected.length;
    final confirmed = await showAlert(
      context,
      all ? 'Hapus Semua Riwayat' : 'Hapus Riwayat',
      all
          ? 'Seluruh $count riwayat pemeriksaan beserta fotonya akan dihapus permanen. Lanjutkan?'
          : '$count riwayat pemeriksaan terpilih beserta fotonya akan dihapus permanen. Lanjutkan?',
      okText: 'Hapus',
      cancelText: 'Batal',
      destructive: true,
    );
    if (confirmed != true || !mounted) return;

    setState(() => _deleting = true);
    try {
      await deleteScans(all ? null : _selected.toList());
      if (!mounted) return;
      setState(() {
        _selecting = false;
        _selected.clear();
      });
      await _fetch(all ? 1 : _page);
    } catch (failure) {
      if (mounted) {
        await showAlert(
          context,
          'Hapus riwayat gagal',
          getSafeErrorMessage(failure, 'Riwayat belum dapat dihapus. Periksa koneksi internet lalu coba lagi.'),
        );
      }
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  Widget _pageButton(IconData icon, String label, bool enabled, int target) => Opacity(
        opacity: enabled ? 1 : 0.35,
        child: Semantics(
          button: true,
          label: label,
          excludeSemantics: true,
          child: InkWell(
            onTap: enabled ? () => _fetch(target) : null,
            borderRadius: BorderRadius.circular(14),
            child: Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.line, width: 1.5),
              ),
              child: Icon(icon, size: 22, color: AppColors.ink),
            ),
          ),
        ),
      );

  Widget _body() {
    if (_loading) {
      return const StateMessage(title: 'Memuat histori pemeriksaan...', loading: true);
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_error!, textAlign: TextAlign.center, style: AppText.body.copyWith(color: AppColors.danger)),
              const SizedBox(height: 20),
              AppButton(title: 'Coba Lagi', onPressed: () => _fetch(_page)),
            ],
          ),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: () => _fetch(1, refresh: true),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 8),
        children: [
          if (_items.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(32, 56, 32, 0),
              child: Column(
                children: [
                  Text('Belum ada histori pemeriksaan.',
                      textAlign: TextAlign.center, style: AppText.lead.copyWith(color: AppColors.ink)),
                  const SizedBox(height: 8),
                  Text('Hasil akan muncul di sini setelah pemeriksaan pertama.',
                      textAlign: TextAlign.center, style: AppText.body.copyWith(color: AppColors.inkMuted)),
                  const SizedBox(height: 20),
                  AppButton(title: 'Mulai Pemeriksaan', onPressed: () => context.push('/process')),
                ],
              ),
            ),
          for (final (index, scan) in _items.indexed) ...[
            if (index > 0) const Divider(height: 0.5, thickness: 0.5, indent: 48, color: AppColors.line),
            _HistoryRow(
              key: ValueKey(scan['id']),
              result: formatDiagnosis(scan['diagnosis'] as String?),
              date: _formatExaminationDate(scan['created_at']),
              tone: getDiagnosisTone(scan['diagnosis'] as String?, scan['status'] as String?),
              selected: _selecting ? _selected.contains(scan['id']) : null,
              onTap: _selecting
                  ? () => setState(() {
                        final id = scan['id'] as String;
                        if (!_selected.remove(id)) _selected.add(id);
                      })
                  : () => context.push('/history/${scan['id']}'),
            ),
          ],
          if (_total > _itemsPerPage)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _pageButton(LucideIcons.chevronLeft, 'Halaman sebelumnya', _page > 1, _page - 1),
                  const SizedBox(width: 20),
                  Text('$_page / $_totalPages',
                      style: AppText.label.copyWith(fontSize: 15)),
                  const SizedBox(width: 20),
                  _pageButton(LucideIcons.chevronRight, 'Halaman berikutnya', _page < _totalPages, _page + 1),
                ],
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.only(top: 24, bottom: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: screenTitle(
                        'Riwayat',
                        _selecting
                            ? '${_selected.length} dipilih'
                            : _total > 0
                                ? '$_total pemeriksaan, halaman $_page dari ${math.max(_totalPages, 1)}'
                                : 'Hasil pemeriksaan Anda tersimpan di sini.',
                        bottom: 12,
                      ),
                    ),
                    if (_total > 0 && !_loading)
                      TextButton(
                        onPressed: _deleting ? null : _toggleSelecting,
                        style: TextButton.styleFrom(
                          foregroundColor: AppColors.tealDeep,
                          minimumSize: const Size(48, 48),
                        ),
                        child: Text(_selecting ? 'Batal' : 'Pilih',
                            style: AppText.button.copyWith(fontSize: 15, color: AppColors.tealDeep)),
                      ),
                  ],
                ),
              ),
              Expanded(child: _body()),
              if (_selecting)
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      AppButton(
                        title: _deleting ? 'Menghapus...' : 'Hapus ${_selected.length} Terpilih',
                        variant: ButtonVariant.danger,
                        disabled: _deleting || _selected.isEmpty,
                        onPressed: () => _delete(all: false),
                      ),
                      const SizedBox(height: 8),
                      AppButton(
                        title: 'Hapus Semua Riwayat',
                        variant: ButtonVariant.quiet,
                        disabled: _deleting,
                        onPressed: () => _delete(all: true),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      );
}

class _HistoryRow extends StatelessWidget {
  const _HistoryRow({
    super.key,
    required this.result,
    required this.date,
    required this.tone,
    required this.onTap,
    this.selected,
  });
  final String result;
  final String date;
  final DiagnosisTone tone;
  final VoidCallback onTap;
  // Null when the list is not in selection mode.
  final bool? selected;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        checked: selected,
        label: '$result, $date',
        excludeSemantics: true,
        child: InkWell(
          onTap: onTap,
          splashColor: AppColors.tealWash,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 72),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
              child: Row(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: tone == DiagnosisTone.neutral ? AppColors.inkFaint : _toneColor(tone),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(result, style: AppText.button.copyWith(height: 22 / 16, color: AppColors.ink)),
                        const SizedBox(height: 2),
                        Text(date, style: AppText.caption.copyWith(color: AppColors.inkMuted)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 14),
                  switch (selected) {
                    null => const Icon(LucideIcons.chevronRight, size: 20, color: AppColors.inkFaint),
                    true => const Icon(LucideIcons.squareCheck, size: 22, color: AppColors.tealDeep),
                    false => const Icon(LucideIcons.square, size: 22, color: AppColors.inkFaint),
                  },
                ],
              ),
            ),
          ),
        ),
      );
}

class _ClassResult {
  const _ClassResult(this.cls, this.probability);
  final SkinClass cls;
  final double probability;
}

class _ExaminationResult {
  _ExaminationResult(Map<String, dynamic> scan)
      : diagnosis = scan['diagnosis'] as String?,
        status = scan['status'] as String?,
        malignantProbability = (scan['malignant_probability'] as num?)?.toDouble(),
        topClassLabel = getSkinClass(scan['top_class'] as String?)?.label ?? dataNotAvailable,
        recommendation = getRecommendation(scan['diagnosis'] as String?),
        classes = _mapClasses(scan['class_probabilities']);

  final String? diagnosis;
  final String? status;
  final double? malignantProbability;
  final String topClassLabel;
  final String recommendation;
  final List<_ClassResult>? classes;

  static List<_ClassResult>? _mapClasses(Object? probabilities) {
    if (probabilities is! Map) return null;
    final classes = [
      for (final cls in skinClasses)
        if (probabilities[cls.code] is num && (probabilities[cls.code] as num).isFinite)
          _ClassResult(cls, (probabilities[cls.code] as num).toDouble()),
    ]..sort((a, b) => b.probability.compareTo(a.probability));
    return classes.isEmpty ? null : classes;
  }
}

enum _ImageState { none, loading, ready, error }

enum _Busy { download, email, delete }

class HistoryDetailScreen extends StatefulWidget {
  const HistoryDetailScreen({super.key, required this.scanId});
  final String scanId;
  @override
  State<HistoryDetailScreen> createState() => _HistoryDetailScreenState();
}

class _HistoryDetailScreenState extends State<HistoryDetailScreen> {
  _ExaminationResult? _result;
  String? _imageUrl;
  bool _loading = true;
  String? _error;
  bool _showAll = false;
  _Busy? _busy;
  _ImageState _imageState = _ImageState.none;

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  Future<void> _fetch() async {
    try {
      final scan = await getScanById(widget.scanId);
      if (!mounted) return;
      if (scan == null) {
        setState(() {
          _error = 'Pemeriksaan tidak ditemukan atau Anda tidak memiliki akses.';
          _loading = false;
        });
        return;
      }
      final hasImage = (scan['image_url'] as String?)?.trim().isNotEmpty ?? false;
      setState(() {
        _result = _ExaminationResult(scan);
        _loading = false;
        if (hasImage) _imageState = _ImageState.loading;
      });
      if (!hasImage) return;
      try {
        final url = await getScanImageUrl(scan['image_url'] as String?);
        if (mounted) setState(() => url == null ? _imageState = _ImageState.error : _imageUrl = url);
      } catch (failure) {
        debugPrint('Gagal mengambil gambar scan: $failure');
        if (mounted) setState(() => _imageState = _ImageState.error);
      }
    } catch (failure) {
      debugPrint('Gagal memuat data pemeriksaan: $failure');
      if (mounted) {
        setState(() {
          _error = getSafeErrorMessage(
              failure, 'Hasil pemeriksaan gagal dimuat. Periksa koneksi internet lalu coba lagi.');
          _loading = false;
        });
      }
    }
  }

  Future<File> _createPdf() async {
    final bytes = await _buildResultPdf(_result!, widget.scanId);
    final file = File('${(await getTemporaryDirectory()).path}/SkinSense-${widget.scanId}.pdf');
    return file.writeAsBytes(bytes, flush: true);
  }

  Future<void> _download() async {
    setState(() => _busy = _Busy.download);
    try {
      final file = await _createPdf();
      await SharePlus.instance.share(ShareParams(
        files: [XFile(file.path, mimeType: 'application/pdf')],
        title: 'Simpan hasil pemeriksaan',
      ));
    } catch (failure) {
      if (mounted) {
        await showAlert(context, 'Gagal membuat hasil', 'Terjadi kesalahan saat membuat PDF.');
      }
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _sendEmail() async {
    final email = supabase.auth.currentUser?.email;
    if (email == null || email.isEmpty) {
      await showAlert(context, 'Email tidak ditemukan', 'Akun ini belum memiliki alamat email.');
      return;
    }
    setState(() => _busy = _Busy.email);
    try {
      final file = await _createPdf();
      await FlutterEmailSender.send(Email(
        recipients: [email],
        subject: 'Hasil Pemeriksaan SkinSense ${widget.scanId}',
        body: 'Berikut terlampir hasil pemeriksaan SkinSense Anda. '
            'Hasil ini merupakan analisis awal dan bukan pengganti diagnosis tenaga medis.',
        attachmentPaths: [file.path],
      ));
    } on PlatformException catch (failure) {
      if (mounted) {
        final noApp = failure.code == 'not_available' || (failure.message ?? '').toLowerCase().contains('no email');
        await showAlert(
          context,
          noApp ? 'Aplikasi email tidak tersedia' : 'Gagal menyiapkan email',
          noApp
              ? 'Pastikan perangkat memiliki aplikasi email yang sudah dikonfigurasi.'
              : 'Terjadi kesalahan saat menyiapkan email.',
        );
      }
    } catch (failure) {
      if (mounted) await showAlert(context, 'Gagal menyiapkan email', 'Terjadi kesalahan saat menyiapkan email.');
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _delete() async {
    final confirmed = await showAlert(
      context,
      'Hapus Riwayat',
      'Hasil pemeriksaan ini beserta fotonya akan dihapus permanen. Lanjutkan?',
      okText: 'Hapus',
      cancelText: 'Batal',
      destructive: true,
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = _Busy.delete);
    try {
      await deleteScans([widget.scanId]);
      if (mounted) context.go('/history');
    } catch (failure) {
      if (mounted) {
        await showAlert(
          context,
          'Hapus riwayat gagal',
          getSafeErrorMessage(failure, 'Riwayat belum dapat dihapus. Periksa koneksi internet lalu coba lagi.'),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final compact = size.width < 360 || MediaQuery.textScalerOf(context).scale(1) > 1.2;
    final result = _result;

    return SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 12, top: 4),
            child: Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => context.canPop() ? context.pop() : context.go('/history'),
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.ink,
                  minimumSize: const Size(0, 48),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                icon: const Icon(LucideIcons.arrowLeft, size: 24),
                label: Text('Kembali', style: AppText.label.copyWith(fontSize: 15)),
              ),
            ),
          ),
          Expanded(
            child: _loading
                ? const StateMessage(title: 'Memuat hasil pemeriksaan...', loading: true)
                : result == null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 32),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(_error ?? 'Hasil pemeriksaan tidak ditemukan.',
                                  textAlign: TextAlign.center,
                                  style: AppText.body.copyWith(color: AppColors.danger)),
                              const SizedBox(height: 16),
                              AppButton(
                                title: 'Kembali',
                                onPressed: () => context.canPop() ? context.pop() : context.go('/history'),
                              ),
                            ],
                          ),
                        ),
                      )
                    : _content(result, compact),
          ),
        ],
      ),
    );
  }

  Widget _content(_ExaminationResult result, bool compact) {
    final classes = result.classes;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 512),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_imageState != _ImageState.none) ...[
                Viewfinder(color: AppColors.paper, child: _scanImage()),
                const SizedBox(height: 20),
              ],
              _Conclusion(result: result, compact: compact),
              const SizedBox(height: 32),
              Text('Probabilitas per Kelas', style: AppText.title.copyWith(color: AppColors.ink)),
              const SizedBox(height: 4),
              Text('Seberapa mirip foto ini dengan setiap jenis lesi yang dikenali model.',
                  style: AppText.body.copyWith(color: AppColors.inkMuted)),
              const SizedBox(height: 8),
              if (classes == null)
                Text(dataNotAvailable, style: AppText.body.copyWith(color: AppColors.ink))
              else ...[
                for (final item in _showAll ? classes : classes.take(3))
                  _ClassRow(key: ValueKey(item.cls.code), item: item),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => setState(() => _showAll = !_showAll),
                    iconAlignment: IconAlignment.end,
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.tealDeep,
                      minimumSize: const Size(0, 48),
                      padding: EdgeInsets.zero,
                    ),
                    icon: Icon(_showAll ? LucideIcons.chevronUp : LucideIcons.chevronDown, size: 20),
                    label: Text(
                      _showAll ? 'Tampilkan Lebih Sedikit' : 'Tampilkan Semua ${classes.length} Kelas',
                      style: AppText.button.copyWith(fontSize: 15, color: AppColors.tealDeep),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 24),
              Text(
                'Hasil ini merupakan analisis awal oleh model di perangkat dan tidak '
                'menggantikan diagnosis atau konsultasi dengan tenaga medis.',
                style: AppText.caption.copyWith(color: AppColors.inkMuted),
              ),
              const SizedBox(height: 20),
              AppButton(
                title: _busy == _Busy.download ? 'Menyiapkan PDF...' : 'Unduh Hasil',
                disabled: _busy != null,
                icon: _busy == _Busy.download
                    ? const _Spinner(color: AppColors.paper)
                    : const Icon(LucideIcons.download, size: 20, color: AppColors.paper),
                onPressed: _download,
              ),
              const SizedBox(height: 12),
              AppButton(
                title: _busy == _Busy.email ? 'Menyiapkan Email...' : 'Kirim Email',
                variant: ButtonVariant.secondary,
                disabled: _busy != null,
                icon: _busy == _Busy.email
                    ? const _Spinner(color: AppColors.ink)
                    : const Icon(LucideIcons.mail, size: 20, color: AppColors.ink),
                onPressed: _sendEmail,
              ),
              const SizedBox(height: 12),
              AppButton(
                title: _busy == _Busy.delete ? 'Menghapus...' : 'Hapus Riwayat',
                variant: ButtonVariant.quiet,
                disabled: _busy != null,
                onPressed: _delete,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _scanImage() {
    final placeholder = Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_imageState == _ImageState.loading) ...[
            const CircularProgressIndicator(color: AppColors.tealDeep),
            const SizedBox(height: 8),
          ],
          Text(_imageState == _ImageState.error ? 'Gambar tidak tersedia.' : 'Memuat gambar...',
              style: AppText.body.copyWith(color: AppColors.inkMuted)),
        ],
      ),
    );
    if (_imageUrl == null || _imageState == _ImageState.error) return placeholder;
    return Image.network(
      _imageUrl!,
      fit: BoxFit.cover,
      semanticLabel: 'Foto lesi hasil pemeriksaan',
      frameBuilder: (context, child, frame, _) {
        if (frame != null && _imageState == _ImageState.loading) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) setState(() => _imageState = _ImageState.ready);
          });
        }
        return AnimatedOpacity(
          opacity: frame == null ? 0 : 1,
          duration: const Duration(milliseconds: 200),
          child: frame == null ? placeholder : child,
        );
      },
      errorBuilder: (context, error, _) {
        debugPrint('Gambar scan gagal dimuat.');
        return Center(
          child: Text('Gambar tidak tersedia.', style: AppText.body.copyWith(color: AppColors.inkMuted)),
        );
      },
    );
  }
}

class _Spinner extends StatelessWidget {
  const _Spinner({required this.color});
  final Color color;
  @override
  Widget build(BuildContext context) =>
      SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5, color: color));
}

class _Conclusion extends StatelessWidget {
  const _Conclusion({required this.result, required this.compact});
  final _ExaminationResult result;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final tone = getDiagnosisTone(result.diagnosis, result.status);
    final accent = _toneColor(tone);
    final icon = switch (tone) {
      DiagnosisTone.safe => LucideIcons.circleCheck,
      DiagnosisTone.danger => LucideIcons.circleAlert,
      DiagnosisTone.neutral => LucideIcons.circleQuestionMark,
    };
    final risk = result.malignantProbability;
    final riskText = formatConfidence(risk);
    final hasRisk = risk != null && riskText != dataNotAvailable;
    final muted = AppText.caption.copyWith(color: AppColors.inkMuted);

    final iconBadge = Container(
      width: 52,
      height: 52,
      decoration: const BoxDecoration(color: AppColors.paper, shape: BoxShape.circle),
      child: Icon(icon, size: 32, color: accent),
    );
    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(formatDiagnosis(result.diagnosis), style: AppText.title.copyWith(color: accent)),
        ),
        const SizedBox(height: 2),
        Text(formatStatus(result.status), style: muted),
      ],
    );

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(color: _toneWash(tone), borderRadius: BorderRadius.circular(24)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (compact)
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [iconBadge, const SizedBox(height: 10), heading])
          else
            Row(children: [iconBadge, const SizedBox(width: 14), Expanded(child: heading)]),
          if (hasRisk) ...[
            const SizedBox(height: 20),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.end,
              spacing: 12,
              children: [
                Text('Skor risiko kanker kulit', style: muted),
                Text(riskText, style: AppText.display.copyWith(color: AppColors.ink)),
              ],
            ),
            const SizedBox(height: 10),
            Semantics(
              label: 'Skor risiko $riskText, ambang deteksi ${formatConfidence(cancerThreshold)}',
              excludeSemantics: true,
              child: SizedBox(
                height: 18,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final width = constraints.maxWidth;
                    return Stack(
                      alignment: Alignment.centerLeft,
                      children: [
                        Container(
                          height: 10,
                          decoration: BoxDecoration(color: AppColors.paper, borderRadius: BorderRadius.circular(5)),
                        ),
                        Container(
                          height: 10,
                          width: width * math.max(risk, 0.02),
                          decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(5)),
                        ),
                        Positioned(
                          left: width * cancerThreshold - 1,
                          child: Container(
                            width: 2,
                            height: 18,
                            decoration: BoxDecoration(color: AppColors.ink, borderRadius: BorderRadius.circular(1)),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Garis menandai ambang ${formatConfidence(cancerThreshold)}. Skor di atas ambang dinyatakan terdeteksi.',
              style: muted,
            ),
          ],
          if (result.topClassLabel != dataNotAvailable) ...[
            const SizedBox(height: 20),
            Text('Paling mirip dengan', style: muted),
            const SizedBox(height: 2),
            Text(result.topClassLabel, style: AppText.lead.copyWith(color: AppColors.ink)),
          ],
          const SizedBox(height: 20),
          Text(result.recommendation, style: AppText.body.copyWith(color: AppColors.ink)),
        ],
      ),
    );
  }
}

class _ClassRow extends StatelessWidget {
  const _ClassRow({super.key, required this.item});
  final _ClassResult item;

  @override
  Widget build(BuildContext context) {
    final percent = formatConfidence(item.probability);
    final group = item.cls.malignant ? 'Ganas / prakanker' : 'Jinak';
    return Semantics(
      label: '${item.cls.label}, $group, $percent',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.line, width: 0.5))),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(item.cls.label, style: AppText.label.copyWith(fontSize: 15, height: 21 / 15)),
                      Text(group, style: AppText.caption.copyWith(color: AppColors.inkMuted)),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  percent,
                  style: AppText.button.copyWith(
                    fontSize: 15,
                    height: 21 / 15,
                    color: AppColors.ink,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                value: math.max(item.probability, 0.01),
                minHeight: 6,
                backgroundColor: AppColors.tealWash,
                color: item.cls.malignant ? AppColors.danger : AppColors.teal,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<List<int>> _buildResultPdf(_ExaminationResult result, String scanId) async {
  pw.Font font(String weight) => pw.Font.ttf(_fontCache[weight]!);
  for (final weight in ['Regular', 'Bold']) {
    _fontCache[weight] ??= await rootBundle.load('assets/fonts/Manrope-$weight.ttf');
  }
  const ink = PdfColor.fromInt(0xFF13283C);
  const teal = PdfColor.fromInt(0xFF0A8F82);
  const line = PdfColor.fromInt(0xFFDFE6E8);
  const wash = PdfColor.fromInt(0xFFE7F4F2);
  const muted = PdfColor.fromInt(0xFF5A6B7B);

  pw.Widget field(String label, String value) => pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 8),
        child: pw.RichText(
          text: pw.TextSpan(children: [
            pw.TextSpan(text: '$label: ', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
            pw.TextSpan(text: value),
          ]),
        ),
      );

  pw.Widget heading(String text) => pw.Container(
        width: double.infinity,
        margin: const pw.EdgeInsets.only(bottom: 10),
        padding: const pw.EdgeInsets.only(bottom: 8),
        decoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: line, width: 2))),
        child: pw.Text(text, style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold)),
      );

  final doc = pw.Document();
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(32),
    theme: pw.ThemeData.withFont(base: font('Regular'), bold: font('Bold')).copyWith(
      defaultTextStyle: pw.TextStyle(color: ink, fontSize: 11),
    ),
    build: (_) => [
      pw.Text('Hasil Pemeriksaan SkinSense',
          style: pw.TextStyle(fontSize: 24, fontWeight: pw.FontWeight.bold, color: teal)),
      pw.SizedBox(height: 6),
      pw.Text('ID pemeriksaan: $scanId'),
      pw.SizedBox(height: 24),
      pw.Container(
        padding: const pw.EdgeInsets.all(18),
        decoration: pw.BoxDecoration(color: wash, borderRadius: pw.BorderRadius.circular(10)),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            heading('Kesimpulan'),
            field('Hasil', formatDiagnosis(result.diagnosis)),
            field('Indikasi terkuat', result.topClassLabel),
            field('Skor risiko kanker kulit',
                '${formatConfidence(result.malignantProbability)} (ambang ${formatConfidence(cancerThreshold)})'),
            field('Status pemeriksaan', formatStatus(result.status)),
            field('Rekomendasi', result.recommendation),
          ],
        ),
      ),
      pw.SizedBox(height: 28),
      heading('Probabilitas per Kelas'),
      if (result.classes == null)
        pw.Text(dataNotAvailable)
      else
        pw.TableHelper.fromTextArray(
          headers: const ['Kelas', 'Kelompok', 'Probabilitas'],
          data: [
            for (final cls in result.classes!)
              [cls.cls.label, cls.cls.malignant ? 'Ganas / prakanker' : 'Jinak', formatConfidence(cls.probability)],
          ],
          border: const pw.TableBorder(horizontalInside: pw.BorderSide(color: line), bottom: pw.BorderSide(color: line)),
          headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
          headerDecoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: line))),
          cellAlignments: {2: pw.Alignment.centerRight},
          headerAlignments: {0: pw.Alignment.centerLeft, 1: pw.Alignment.centerLeft, 2: pw.Alignment.centerRight},
          cellPadding: const pw.EdgeInsets.symmetric(vertical: 6, horizontal: 4),
        ),
      pw.SizedBox(height: 28),
      pw.Text(
        'Hasil ini merupakan analisis awal dan tidak menggantikan diagnosis atau konsultasi dengan tenaga medis.',
        style: const pw.TextStyle(fontSize: 9, color: muted),
      ),
    ],
  ));
  return doc.save();
}

final _fontCache = <String, ByteData?>{};
