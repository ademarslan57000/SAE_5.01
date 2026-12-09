import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui';
import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:tflite_flutter/tflite_flutter.dart';
import '../modele/detection.dart';
import 'modele_service.dart';

class TfliteService {
  Interpreter? _interpreter;
  List<String> _labels = [];
  int _inputSize = 640;
  bool _isNchw = false;
  TensorType _inputType = TensorType.float32;
  double _inputScale = 1.0 / 255.0;
  int _inputZeroPoint = 0;
  bool _isLoaded = false;
  String _versionActive = 'v2-assets';

  Float32List? _floatInputBuffer;
  Int8List? _int8InputBuffer;
  Uint8List? _uint8InputBuffer;
  ByteBuffer? _outputByteBuffer;
  List<int> _outputShape = [];
  TensorType _outputType = TensorType.float32;
  double _outputScale = 1.0 / 255.0;
  int _outputZeroPoint = 0;

  // Cache des tables de correspondance pixels (recalculé uniquement si la résolution caméra change)
  int _cachedCamW = -1;
  int _cachedCamH = -1;
  int _cachedOrientation = -1;
  bool _cachedIsFront = false;
  Int32List? _srcXTable;
  Int32List? _srcYTable;

  bool get isLoaded => _isLoaded;
  String get versionActive => _versionActive;
  bool get detecteClassePersonne => _labels.contains('person');

  static const Map<String, String> _nomsAffichage = {
    'helmet': 'Casque',
    'vest': 'Gilet HV',
    'gloves': 'Gants',
    'boots': 'Chaussures',
    'goggles': 'Lunettes',
    'ears': 'Casque audio',
    'harness': 'Harnais',
    'mask': 'Masque',
    'person': 'Personne',
  };

  InterpreterOptions _creerOptions({required bool avecGpu}) {
    final options = InterpreterOptions()..threads = 4;
    if (avecGpu) {
      try {
        options.addDelegate(GpuDelegateV2());
        return options;
      } catch (_) {}
    }
    try {
      options.addDelegate(XNNPackDelegate());
    } catch (_) {}
    return options;
  }

  Future<bool> chargerModele({
    String modelAsset = 'assets/best.tflite',
    String labelsAsset = 'assets/labels.txt',
  }) async {
    try {
      _interpreter?.close();
      _interpreter = null;
      _isLoaded = false;
      _cachedCamW = -1;

      final modeleImporte = await ModeleService.getModeleActif();
      String contenuLabels;
      String backend = 'GPU';

      if (modeleImporte != null) {
        try {
          _interpreter = Interpreter.fromFile(
            File(modeleImporte.fichierTflite),
            options: _creerOptions(avecGpu: true),
          );
        } catch (_) {
          backend = 'CPU-XNNPack';
          _interpreter = Interpreter.fromFile(
            File(modeleImporte.fichierTflite),
            options: _creerOptions(avecGpu: false),
          );
        }
        contenuLabels = await File(modeleImporte.fichierLabels).readAsString();
        _versionActive = modeleImporte.version;
      } else {
        try {
          _interpreter = await Interpreter.fromAsset(
            modelAsset,
            options: _creerOptions(avecGpu: true),
          );
        } catch (_) {
          backend = 'CPU-XNNPack';
          _interpreter = await Interpreter.fromAsset(
            modelAsset,
            options: _creerOptions(avecGpu: false),
          );
        }
        contenuLabels = await rootBundle.loadString(labelsAsset);
        _versionActive = 'v2-assets';
      }

      final inputTensor = _interpreter!.getInputTensor(0);
      final inShape = inputTensor.shape;
      _isNchw = inShape.length == 4 && inShape[1] == 3 && inShape[3] != 3;
      _inputSize = _isNchw ? inShape[2] : inShape[1];
      _inputType = inputTensor.type;
      _inputScale = inputTensor.params.scale;
      _inputZeroPoint = inputTensor.params.zeroPoint;

      final int nbElementsIn = _inputSize * _inputSize * 3;
      _floatInputBuffer = _inputType == TensorType.float32 ? Float32List(nbElementsIn) : null;
      _int8InputBuffer = _inputType == TensorType.int8 ? Int8List(nbElementsIn) : null;
      _uint8InputBuffer = _inputType == TensorType.uint8 ? Uint8List(nbElementsIn) : null;

      final outTensor = _interpreter!.getOutputTensor(0);
      _outputShape = outTensor.shape;
      _outputType = outTensor.type;
      _outputScale = outTensor.params.scale;
      _outputZeroPoint = outTensor.params.zeroPoint;

      final int nbElementsOut = _outputShape.fold(1, (a, b) => a * b);
      if (_outputType == TensorType.int8 || _outputType == TensorType.uint8) {
        _outputByteBuffer = Uint8List(nbElementsOut).buffer;
      } else {
        _outputByteBuffer = Float32List(nbElementsOut).buffer;
      }

      _labels = contenuLabels
          .split('\n')
          .map((l) => l.trim().toLowerCase())
          .where((l) => l.isNotEmpty)
          .toList();

      _isLoaded = true;
      debugPrint(
        'TFLite [$_versionActive] ($backend) | Entrée: ${_inputSize}x$_inputSize '
        '(${_isNchw ? "NCHW" : "NHWC"}, $_inputType) | Sortie: $_outputShape',
      );
      return true;
    } catch (e) {
      debugPrint('Impossible de charger le modèle TFLite : $e');
      _isLoaded = false;
      return false;
    }
  }

  List<Detection> detecterSurFrame(
    CameraImage cameraImage, {
    int sensorOrientation = 90,
    bool isFrontCamera = false,
    double seuilConfiance = 0.50,
  }) {
    if (!_isLoaded || _interpreter == null || _labels.isEmpty || _outputByteBuffer == null) {
      return [];
    }

    try {
      final ByteBuffer? inputBuffer = _remplirBufferDepuisCamera(
        cameraImage,
        sensorOrientation: sensorOrientation,
        isFrontCamera: isFrontCamera,
      );
      if (inputBuffer == null) return [];

      _interpreter!.run(inputBuffer, _outputByteBuffer!);

      final List<Detection> brutes = _decoderSortieYoloDepuisBuffer(seuilConfiance);
      return _appliquerNMS(brutes, iouThreshold: 0.45);
    } catch (e, stack) {
      debugPrint('Erreur inférence TFLite : $e\n$stack');
      return [];
    }
  }

  void _mettreAJourTablesCoordonnees(int camW, int camH, int orientation, bool isFront) {
    if (_cachedCamW == camW &&
        _cachedCamH == camH &&
        _cachedOrientation == orientation &&
        _cachedIsFront == isFront &&
        _srcXTable != null &&
        _srcYTable != null) {
      return;
    }

    final int size = _inputSize;
    final bool swapAxes = orientation == 90 || orientation == 270;
    final int rotW = swapAxes ? camH : camW;
    final int rotH = swapAxes ? camW : camH;

    final sx = Int32List(size);
    final sy = Int32List(size);

    for (int i = 0; i < size; i++) {
      int rx = (i * rotW) ~/ size;
      if (isFront) rx = rotW - 1 - rx;
      final int ry = (i * rotH) ~/ size;

      if (orientation == 90) {
        sx[i] = ry.clamp(0, camW - 1);
        sy[i] = (camH - 1 - rx).clamp(0, camH - 1);
      } else if (orientation == 270) {
        sx[i] = (camW - 1 - ry).clamp(0, camW - 1);
        sy[i] = rx.clamp(0, camH - 1);
      } else if (orientation == 180) {
        sx[i] = (camW - 1 - rx).clamp(0, camW - 1);
        sy[i] = (camH - 1 - ry).clamp(0, camH - 1);
      } else {
        sx[i] = rx.clamp(0, camW - 1);
        sy[i] = ry.clamp(0, camH - 1);
      }
    }

    _srcXTable = sx;
    _srcYTable = sy;
    _cachedCamW = camW;
    _cachedCamH = camH;
    _cachedOrientation = orientation;
    _cachedIsFront = isFront;
  }

  ByteBuffer? _remplirBufferDepuisCamera(
    CameraImage image, {
    required int sensorOrientation,
    required bool isFrontCamera,
  }) {
    final int camW = image.width;
    final int camH = image.height;
    final bool isYuv = image.format.group == ImageFormatGroup.yuv420;
    final bool isBgra = image.format.group == ImageFormatGroup.bgra8888;
    if (!isYuv && !isBgra) return null;

    _mettreAJourTablesCoordonnees(camW, camH, sensorOrientation, isFrontCamera);
    final Int32List sxTable = _srcXTable!;
    final Int32List syTable = _srcYTable!;
    final bool swapAxes = sensorOrientation == 90 || sensorOrientation == 270;

    final yPlane = image.planes[0].bytes;
    final int yRowStride = image.planes[0].bytesPerRow;
    final uPlane = isYuv ? image.planes[1].bytes : yPlane;
    final vPlane = isYuv ? image.planes[2].bytes : yPlane;
    final int uvRowStride = isYuv ? image.planes[1].bytesPerRow : 0;
    final int uvPixelStride = isYuv ? (image.planes[1].bytesPerPixel ?? 1) : 1;

    final int size = _inputSize;
    final int planeSize = size * size;
    final int planeSize2 = planeSize << 1;
    final bool isFloat = _inputType == TensorType.float32;
    final bool isInt8 = _inputType == TensorType.int8;
    const double norm = 1.0 / 255.0;

    final Float32List? fBuf = _floatInputBuffer;
    final Int8List? i8Buf = _int8InputBuffer;
    final Uint8List? u8Buf = _uint8InputBuffer;
    final double invScale = _inputScale > 0 ? (1.0 / (255.0 * _inputScale)) : 1.0;

    int idx = 0;
    for (int ty = 0; ty < size; ty++) {
      final int fixedSrcX = swapAxes ? sxTable[ty] : 0;
      final int fixedSrcY = swapAxes ? 0 : syTable[ty];

      for (int tx = 0; tx < size; tx++) {
        final int srcX = swapAxes ? fixedSrcX : sxTable[tx];
        final int srcY = swapAxes ? syTable[tx] : fixedSrcY;

        int r, g, b;
        if (isYuv) {
          final int yVal = yPlane[srcY * yRowStride + srcX];
          final int uvIdx = (srcY >> 1) * uvRowStride + (srcX >> 1) * uvPixelStride;
          final int uVal = uPlane[uvIdx] - 128;
          final int vVal = vPlane[uvIdx] - 128;

          r = yVal + ((1436 * vVal) >> 10);
          g = yVal - ((352 * uVal + 731 * vVal) >> 10);
          b = yVal + ((1815 * uVal) >> 10);

          if (r < 0) r = 0; else if (r > 255) r = 255;
          if (g < 0) g = 0; else if (g > 255) g = 255;
          if (b < 0) b = 0; else if (b > 255) b = 255;
        } else {
          final int offset = srcY * yRowStride + srcX * 4;
          r = yPlane[offset + 2];
          g = yPlane[offset + 1];
          b = yPlane[offset];
        }

        if (isFloat) {
          if (_isNchw) {
            fBuf![idx] = r * norm;
            fBuf[planeSize + idx] = g * norm;
            fBuf[planeSize2 + idx] = b * norm;
            idx++;
          } else {
            fBuf![idx++] = r * norm;
            fBuf[idx++] = g * norm;
            fBuf[idx++] = b * norm;
          }
        } else if (isInt8) {
          final int qr = _inputScale > 0 ? ((r * invScale + _inputZeroPoint).round().clamp(-128, 127)) : (r - 128);
          final int qg = _inputScale > 0 ? ((g * invScale + _inputZeroPoint).round().clamp(-128, 127)) : (g - 128);
          final int qb = _inputScale > 0 ? ((b * invScale + _inputZeroPoint).round().clamp(-128, 127)) : (b - 128);
          if (_isNchw) {
            i8Buf![idx] = qr;
            i8Buf[planeSize + idx] = qg;
            i8Buf[planeSize2 + idx] = qb;
            idx++;
          } else {
            i8Buf![idx++] = qr;
            i8Buf[idx++] = qg;
            i8Buf[idx++] = qb;
          }
        } else {
          final int qr = _inputScale > 0 ? ((r * invScale + _inputZeroPoint).round().clamp(0, 255)) : r;
          final int qg = _inputScale > 0 ? ((g * invScale + _inputZeroPoint).round().clamp(0, 255)) : g;
          final int qb = _inputScale > 0 ? ((b * invScale + _inputZeroPoint).round().clamp(0, 255)) : b;
          if (_isNchw) {
            u8Buf![idx] = qr;
            u8Buf[planeSize + idx] = qg;
            u8Buf[planeSize2 + idx] = qb;
            idx++;
          } else {
            u8Buf![idx++] = qr;
            u8Buf[idx++] = qg;
            u8Buf[idx++] = qb;
          }
        }
      }
    }

    if (isFloat) return fBuf!.buffer;
    if (isInt8) return i8Buf!.buffer;
    return u8Buf!.buffer;
  }

  List<Detection> _decoderSortieYoloDepuisBuffer(double seuil) {
    if (_outputShape.length < 3) return [];

    final bool transpose = _outputShape[1] < _outputShape[2];
    final int nbBoites = transpose ? _outputShape[2] : _outputShape[1];
    final int nbCanaux = transpose ? _outputShape[1] : _outputShape[2];
    final int nbClasses = min(_labels.length, nbCanaux - 4);
    if (nbClasses <= 0) return [];

    final bool isFloat = _outputType == TensorType.float32;
    final bool isInt8 = _outputType == TensorType.int8;
    final Float32List? fOut = isFloat ? _outputByteBuffer!.asFloat32List() : null;
    final Int8List? i8Out = isInt8 ? _outputByteBuffer!.asInt8List() : null;
    final Uint8List? u8Out = (!isFloat && !isInt8) ? _outputByteBuffer!.asUint8List() : null;
    final double s = _outputScale > 0 ? _outputScale : (1.0 / 255.0);

    double lireVal(int canal, int boite) {
      final int flatIdx = transpose ? (canal * nbBoites + boite) : (boite * nbCanaux + canal);
      if (isFloat) return fOut![flatIdx];
      if (isInt8) return (i8Out![flatIdx] - _outputZeroPoint) * s;
      return (u8Out![flatIdx] - _outputZeroPoint) * s;
    }

    final List<Detection> detections = [];
    for (int i = 0; i < nbBoites; i++) {
      double maxScore = 0.0;
      int bestClassIdx = 0;

      for (int c = 0; c < nbClasses; c++) {
        final double score = lireVal(4 + c, i);
        if (score > maxScore) {
          maxScore = score;
          bestClassIdx = c;
        }
      }

      if (maxScore < seuil) continue;

      double cx = lireVal(0, i);
      double cy = lireVal(1, i);
      double w = lireVal(2, i);
      double h = lireVal(3, i);

      if (w > 1.5 || h > 1.5) {
        cx /= _inputSize;
        cy /= _inputSize;
        w /= _inputSize;
        h /= _inputSize;
      }

      final double left = (cx - w / 2).clamp(0.0, 1.0);
      final double top = (cy - h / 2).clamp(0.0, 1.0);
      final double width = w.clamp(0.0, 1.0 - left);
      final double height = h.clamp(0.0, 1.0 - top);

      final String classId = _labels[bestClassIdx];
      detections.add(
        Detection(
          idEquipement: classId,
          label: _nomsAffichage[classId] ?? classId,
          confidence: maxScore,
          boundingBox: Rect.fromLTWH(left, top, width, height),
        ),
      );
    }

    return detections;
  }

  List<Detection> _appliquerNMS(List<Detection> detections, {double iouThreshold = 0.45}) {
    detections.sort((a, b) => b.confidence.compareTo(a.confidence));
    final List<Detection> retenues = [];

    for (final det in detections) {
      bool chevauchement = false;
      for (final gardee in retenues) {
        if (det.idEquipement == gardee.idEquipement &&
            _calculerIoU(det.boundingBox, gardee.boundingBox) > iouThreshold) {
          chevauchement = true;
          break;
        }
      }
      if (!chevauchement) {
        retenues.add(det);
      }
    }
    return retenues;
  }

  double _calculerIoU(Rect a, Rect b) {
    final inter = a.intersect(b);
    if (inter.width <= 0 || inter.height <= 0) return 0.0;
    final interArea = inter.width * inter.height;
    final unionArea = (a.width * a.height) + (b.width * b.height) - interArea;
    return unionArea <= 0 ? 0.0 : interArea / unionArea;
  }

  void dispose() {
    _interpreter?.close();
    _interpreter = null;
    _isLoaded = false;
  }
}
