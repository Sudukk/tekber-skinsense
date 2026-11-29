import 'dart:math' as math;
import 'dart:typed_data';

const modelVersion = 'mobileone_s4_distilled_skin10_v1';
const modelInputSize = 256;
const cancerThreshold = 0.315;

class SkinClass {
  const SkinClass(this.code, this.label, this.malignant);
  final String code;
  final String label;
  final bool malignant;
}

const skinClasses = [
  SkinClass('melanoma_invasive', 'Melanoma Invasif', true),
  SkinClass('melanoma_in_situ', 'Melanoma In Situ', true),
  SkinClass('basal_cell_carcinoma', 'Karsinoma Sel Basal', true),
  SkinClass('scc_invasive', 'Karsinoma Sel Skuamosa Invasif', true),
  SkinClass('scc_in_situ', 'Karsinoma Sel Skuamosa In Situ', true),
  SkinClass('actinic_keratosis', 'Keratosis Aktinik', true),
  SkinClass('melanocytic_nevus', 'Nevus Melanositik (Tahi Lalat)', false),
  SkinClass('benign_keratosis', 'Keratosis Jinak', false),
  SkinClass('dermatofibroma', 'Dermatofibroma', false),
  SkinClass('vascular_lesion', 'Lesi Vaskular', false),
];

SkinClass? getSkinClass(String? code) {
  final index = skinClasses.indexWhere((skin) => skin.code == code);
  return index == -1 ? null : skinClasses[index];
}

class SkinPrediction {
  const SkinPrediction({
    required this.cancerDetected,
    required this.malignantProbability,
    required this.topClass,
    required this.classProbabilities,
  });
  final bool cancerDetected;
  final double malignantProbability;
  final String topClass;
  final Map<String, double> classProbabilities;
}

const _imagenetMean = [0.485, 0.456, 0.406];
const _imagenetStd = [0.229, 0.224, 0.225];

// Converts RGBA pixels (HWC) into a normalized CHW tensor for the model.
Float32List rgbaToInputTensor(Uint8List rgba, [int size = modelInputSize]) {
  final pixelCount = size * size;
  if (rgba.length < pixelCount * 4) {
    throw ArgumentError('Ukuran gambar tidak sesuai input model.');
  }
  final tensor = Float32List(pixelCount * 3);
  for (var channel = 0; channel < 3; channel++) {
    final offset = channel * pixelCount;
    final mean = _imagenetMean[channel];
    final std = _imagenetStd[channel];
    for (var pixel = 0; pixel < pixelCount; pixel++) {
      tensor[offset + pixel] = (rgba[pixel * 4 + channel] / 255 - mean) / std;
    }
  }
  return tensor;
}

double _sigmoid(double x) => 1 / (1 + math.exp(-x));

List<double> _softmax(List<double> logits) {
  final peak = logits.reduce(math.max);
  final exps = logits.map((logit) => math.exp(logit - peak)).toList();
  final total = exps.fold<double>(0, (sum, value) => sum + value);
  return exps.map((value) => value / total).toList();
}

SkinPrediction interpretOutputs(double binaryLogit, List<double> classLogits) {
  if (!binaryLogit.isFinite ||
      classLogits.length != skinClasses.length ||
      !classLogits.every((logit) => logit.isFinite)) {
    throw ArgumentError('Output model tidak valid.');
  }
  final malignantProbability = _sigmoid(binaryLogit);
  final cancerDetected = malignantProbability >= cancerThreshold;
  final probabilities = _softmax(classLogits);

  // The top class is picked only among classes that agree with the binary head.
  int? bestIndex;
  for (var i = 0; i < skinClasses.length; i++) {
    if (skinClasses[i].malignant != cancerDetected) continue;
    if (bestIndex == null || probabilities[i] > probabilities[bestIndex]) {
      bestIndex = i;
    }
  }

  return SkinPrediction(
    cancerDetected: cancerDetected,
    malignantProbability: malignantProbability,
    topClass: skinClasses[bestIndex!].code,
    classProbabilities: {
      for (var i = 0; i < skinClasses.length; i++)
        skinClasses[i].code: probabilities[i],
    },
  );
}

const dataNotAvailable = 'Data tidak tersedia';
const resultNotAvailable = 'Hasil belum tersedia';

String formatConfidence(num? value) {
  if (value == null || !value.isFinite || value < 0 || value > 1) {
    return dataNotAvailable;
  }
  final text = (value * 100).toStringAsFixed(1);
  return '${text.endsWith('.0') ? text.substring(0, text.length - 2) : text}%';
}

final _separatorPattern = RegExp(r'[\s-]+');
final _whitespacePattern = RegExp(r'\s+');
final _nonDigitPattern = RegExp(r'\D');
final _phonePattern = RegExp(r'^[\d+().\-\s]+$');
final _isoDatePattern = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

String normalizeResultValue(String? value) =>
    (value ?? '').trim().toLowerCase().replaceAll(_separatorPattern, '_');

const _emptyValues = {
  '',
  'null',
  'undefined',
  'nan',
  'infinity',
  '_infinity',
  'unknown',
  'unavailable',
  'data_tidak_tersedia',
  'tingkat_keyakinan',
};

const _diagnosisLabels = {
  'cancer_detected': 'Kanker Kulit Terdeteksi',
  'not_detected': 'Kanker Kulit Tidak Terdeteksi',
  'non_melanoma': 'Non Melanoma',
  'nonmelanoma': 'Non Melanoma',
  'melanoma': 'Melanoma',
  'risk_detected': 'Risiko Terdeteksi',
  'low_risk': 'Risiko Rendah',
  'high_risk': 'Risiko Tinggi',
  'high_severity': 'Risiko Tinggi',
};

const _statusLabels = {
  'completed': 'Selesai',
  'pending': 'Diproses',
  'processing': 'Diproses',
  'queued': 'Dalam Antrean',
};

String _toTitleCase(String snake) => snake
    .split('_')
    .where((word) => word.isNotEmpty)
    .map((word) => '${word[0].toUpperCase()}${word.substring(1)}')
    .join(' ');

String formatDiagnosis(String? value) {
  final key = normalizeResultValue(value);
  if (_emptyValues.contains(key) || _waitingValues.contains(key)) {
    return resultNotAvailable;
  }
  return _diagnosisLabels[key] ?? _toTitleCase(key);
}

String formatStatus(String? value) {
  final key = normalizeResultValue(value);
  if (_emptyValues.contains(key)) return dataNotAvailable;
  return _statusLabels[key] ?? _diagnosisLabels[key] ?? _toTitleCase(key);
}

enum DiagnosisTone { safe, danger, neutral }

const detectedValues = {
  'cancer_detected',
  'melanoma',
  'risk_detected',
  'high_risk',
  'high_severity',
};
const notDetectedValues = {'not_detected', 'non_melanoma', 'nonmelanoma'};
// 'unknown' is in _emptyValues too, so formatDiagnosis treats it the same.
const _waitingValues = {'pending', 'processing', 'queued', 'unknown'};
const _dangerStatuses = {
  'risk_detected',
  'high_risk',
  'high_severity',
  'critical',
};

DiagnosisTone getDiagnosisTone(String? diagnosis, String? status) {
  final diagnosisKey = normalizeResultValue(diagnosis);
  final statusKey = normalizeResultValue(status);
  if (_waitingValues.contains(diagnosisKey) ||
      _waitingValues.contains(statusKey)) {
    return DiagnosisTone.neutral;
  }
  if (detectedValues.contains(diagnosisKey) ||
      _dangerStatuses.contains(statusKey)) {
    return DiagnosisTone.danger;
  }
  if (notDetectedValues.contains(diagnosisKey)) return DiagnosisTone.safe;
  return DiagnosisTone.neutral;
}

String getRecommendation(String? diagnosis) {
  final key = normalizeResultValue(diagnosis);
  if (detectedValues.contains(key)) {
    return 'Segera konsultasikan lesi ini ke dokter spesialis kulit untuk '
        'pemeriksaan dermoskopi dan, bila perlu, biopsi.';
  }
  if (notDetectedValues.contains(key)) {
    return 'Tidak ditemukan indikasi kanker kulit. Tetap pantau lesi dan periksakan '
        'ke dokter bila ukuran, bentuk, atau warnanya berubah, gatal, atau berdarah.';
  }
  return dataNotAvailable;
}

String normalizeText(String? value) => (value ?? '').trim();

String normalizePhone(String? value) =>
    normalizeText(value).replaceAll(_whitespacePattern, ' ');

bool isValidPhone(String? value) {
  final phone = normalizePhone(value);
  if (!_phonePattern.hasMatch(phone)) return false;
  return phone.replaceAll(_nonDigitPattern, '').length >= 3;
}

bool isValidBirthDate(String? value) {
  final match = _isoDatePattern.firstMatch(normalizeText(value));
  if (match == null) return false;
  final year = int.parse(match.group(1)!);
  final month = int.parse(match.group(2)!);
  final day = int.parse(match.group(3)!);
  if (year < 1) return false;
  // DateTime rolls invalid dates over (Feb 30 -> Mar 2), so a round trip
  // that keeps the same month and day means the date really exists.
  final date = DateTime.utc(year, month, day);
  return date.month == month && date.day == day;
}

// Non-string values (e.g. a number from a bad row) count as missing
// instead of throwing a TypeError.
String? _stringField(Map<String, dynamic> map, String key) {
  final value = map[key];
  return value is String ? value : null;
}

bool isProfileComplete(Map<String, dynamic>? profile) {
  if (profile == null) return false;
  return normalizeText(_stringField(profile, 'full_name')).isNotEmpty &&
      isValidPhone(_stringField(profile, 'phone')) &&
      isValidBirthDate(_stringField(profile, 'birth_date')) &&
      normalizeText(_stringField(profile, 'gender')).isNotEmpty;
}

const _monthNames = [
  'Januari',
  'Februari',
  'Maret',
  'April',
  'Mei',
  'Juni',
  'Juli',
  'Agustus',
  'September',
  'Oktober',
  'November',
  'Desember',
];

List<int> _dateParts(String value) =>
    value.trim().split('-').map(int.parse).toList();

String _pad(int number, int width) => number.toString().padLeft(width, '0');

DateTime? parseCalendarDate(String value) {
  if (!isValidBirthDate(value)) return null;
  final [year, month, day] = _dateParts(value);
  // Noon avoids the date shifting across a DST/timezone boundary.
  return DateTime(year, month, day, 12);
}

String serializeCalendarDate(DateTime date) =>
    '${_pad(date.year, 4)}-${_pad(date.month, 2)}-${_pad(date.day, 2)}';

bool isAllowedBirthDate(String value, [DateTime? today]) {
  if (!isValidBirthDate(value)) return false;
  final todayText = serializeCalendarDate(today ?? DateTime.now());
  return value.trim().compareTo(todayText) <= 0;
}

String formatBirthDate(String value) {
  if (!isValidBirthDate(value)) return '';
  final [year, month, day] = _dateParts(value);
  return '$day ${_monthNames[month - 1]} ${_pad(year, 4)}';
}

const _networkHints = [
  'network',
  'fetch',
  'socket',
  'host lookup',
  'connection',
];

const _authMessages = {
  'invalid login credentials': 'Email atau password salah.',
  'email not confirmed': 'Email belum dikonfirmasi. Periksa inbox Anda.',
  'user already registered': 'Email tersebut sudah terdaftar.',
  'password': 'Password tidak memenuhi persyaratan.',
};

String getSafeErrorMessage(
  Object? error,
  String fallback, {
  bool auth = false,
}) {
  final message = _errorText(error).toLowerCase();

  if (_networkHints.any(message.contains)) {
    return 'Koneksi bermasalah. Periksa internet lalu coba lagi.';
  }

  if (auth) {
    // Checked in insertion order, so the generic 'password' match comes last.
    for (final entry in _authMessages.entries) {
      if (message.contains(entry.key)) return entry.value;
    }
  }

  return fallback;
}

String _errorText(Object? error) {
  if (error == null) return '';
  try {
    final message = (error as dynamic).message;
    if (message is String) return message;
  } catch (_) {}
  return error.toString();
}
