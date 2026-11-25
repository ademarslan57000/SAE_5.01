import 'dart:math';
import 'dart:ui';
import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:tflite_flutter/tflite_flutter.dart';
import '../modele/detection.dart';

class TfliteService {
  Interpreter? _interpreter;
  List<String> _labels = [];
  int _inputSize = 640;
  TensorType _inputType = TensorType.float32;
  double _inputScale = 1.0 / 255.0;
  int _inputZeroPoint = 0;
  bool _isLoaded = false;

  bool get isLoaded => _isLoaded;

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

  Future<bool> chargerModele({
    String modelAsset = 'assets/model_v2.tflite',
    String labelsAsset = 'assets/labels.txt',
  }) async {
    try {
      final options = InterpreterOptions()..threads = 4;
      _interpreter = await Interpreter.fromAsset(modelAsset, options: options);

      final inputTensor = _interpreter!.getInputTensor(0);
      _inputSize = inputTensor.shape[1];
      _inputType = inputTensor.type;
      _inputScale = inputTensor.params.scale;
      _inputZeroPoint = inputTensor.params.zeroPoint;

      final outTensor = _interpreter!.getOutputTensor(0);

      final contenuLabels = await rootBundle.loadString(labelsAsset);
      _labels = contenuLabels
          .split('\n')
          .map((l) => l.trim().toLowerCase())
          .where((l) => l.isNotEmpty)
          .toList();

      _isLoaded = true;
      debugPrint(
        'TFLite chargé | Entrée: ${_inputSize}x$_inputSize ($_inputType, scale=$_inputScale, zp=$_inputZeroPoint) '
        '| Sortie: ${outTensor.shape} (${outTensor.type}, scale=${outTensor.params.scale}, zp=${outTensor.params.zeroPoint})',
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
    if (!_isLoaded || _interpreter == null || _labels.isEmpty) {
      return [];
    }

    try {
      // 1. Conversion directe YUV420/BGRA -> tenseur d'entrée (int8, uint8 ou float32)
      final input = _construireTenseurDepuisCamera(
        cameraImage,
        sensorOrientation: sensorOrientation,
        isFrontCamera: isFrontCamera,
      );
      if (input == null) return [];

      // 2. Exécution de l'inférence et déquantification de la sortie
      final outputTensors = _interpreter!.getOutputTensors();
      final List<Detection> brutes = [];

      if (outputTensors.length == 1) {
        final outTensor = outputTensors[0];
        final shape = outTensor.shape;
        final List<List<double>> matriceDequantifiee = _executerSortieUnique(
          input,
          shape,
          outTensor.type,
          outTensor.params.scale,
          outTensor.params.zeroPoint,
        );

        brutes.addAll(_decoderSortieYolo(matriceDequantifiee, shape, seuilConfiance));
      } else if (outputTensors.length >= 3) {
        final numDetections = outputTensors[1].shape[1];
        final boxes = List.generate(
          1,
          (_) => List.generate(numDetections, (_) => List<double>.filled(4, 0.0)),
        );
        final classes = List.generate(1, (_) => List<double>.filled(numDetections, 0.0));
        final scores = List.generate(1, (_) => List<double>.filled(numDetections, 0.0));
        final count = List<double>.filled(1, 0.0);

        final outputs = <int, Object>{
          0: boxes,
          1: classes,
          2: scores,
          if (outputTensors.length >= 4) 3: count,
        };

        _interpreter!.runForMultipleInputs([input], outputs);
        brutes.addAll(_decoderSortieSsd(boxes[0], classes[0], scores[0], seuilConfiance));
      }

      // 3. Suppression des boîtes superposées (NMS)
      return _appliquerNMS(brutes, iouThreshold: 0.45);
    } catch (e, stack) {
      debugPrint('Erreur inférence TFLite : $e\n$stack');
      return [];
    }
  }

  /// Exécute le modèle pour une sortie YOLO unique (int8, uint8 ou float32) et renvoie une matrice [dim1][dim2] en double
  List<List<double>> _executerSortieUnique(
    Object input,
    List<int> shape,
    TensorType outType,
    double scale,
    int zeroPoint,
  ) {
    final int d1 = shape[1];
    final int d2 = shape[2];

    if (outType == TensorType.int8 || outType == TensorType.uint8) {
      final rawOutput = List.generate(
        shape[0],
        (_) => List.generate(d1, (_) => List<int>.filled(d2, 0)),
      );

      _interpreter!.run(input, rawOutput);

      final double s = scale > 0 ? scale : (1.0 / 255.0);
      final matriceRaw = rawOutput[0];

      return List.generate(
        d1,
        (i) => List<double>.generate(
          d2,
          (j) => (matriceRaw[i][j] - zeroPoint) * s,
          growable: false,
        ),
        growable: false,
      );
    } else {
      final floatOutput = List.generate(
        shape[0],
        (_) => List.generate(d1, (_) => List<double>.filled(d2, 0.0)),
      );

      _interpreter!.run(input, floatOutput);
      return floatOutput[0];
    }
  }

  /// Échantillonne, tourne et quantifie directement les pixels caméra à la taille _inputSize x _inputSize
  Object? _construireTenseurDepuisCamera(
    CameraImage image, {
    required int sensorOrientation,
    required bool isFrontCamera,
  }) {
    final int camW = image.width;
    final int camH = image.height;
    final bool swapAxes = sensorOrientation == 90 || sensorOrientation == 270;
    final int rotW = swapAxes ? camH : camW;
    final int rotH = swapAxes ? camW : camH;

    final bool isInt8 = _inputType == TensorType.int8;
    final bool isUint8 = _inputType == TensorType.uint8;
    final bool isQuant = isInt8 || isUint8;

    final bool isYuv = image.format.group == ImageFormatGroup.yuv420;
    final bool isBgra = image.format.group == ImageFormatGroup.bgra8888;
    if (!isYuv && !isBgra) return null;

    final yPlane = image.planes[0].bytes;
    final int yRowStride = image.planes[0].bytesPerRow;
    final uPlane = isYuv ? image.planes[1].bytes : yPlane;
    final vPlane = isYuv ? image.planes[2].bytes : yPlane;
    final int uvRowStride = isYuv ? image.planes[1].bytesPerRow : 0;
    final int uvPixelStride = isYuv ? (image.planes[1].bytesPerPixel ?? 1) : 1;

    int quantizeChannel(int pixel255) {
      if (isInt8) {
        if (_inputScale > 0) {
          return (((pixel255 / 255.0) / _inputScale) + _inputZeroPoint)
              .round()
              .clamp(-128, 127);
        }
        return (pixel255 - 128).clamp(-128, 127);
      } else {
        if (_inputScale > 0) {
          return (((pixel255 / 255.0) / _inputScale) + _inputZeroPoint)
              .round()
              .clamp(0, 255);
        }
        return pixel255.clamp(0, 255);
      }
    }

    List<int> pixelQuant(int tx, int ty) {
      int rx = (tx * rotW) ~/ _inputSize;
      final int ry = (ty * rotH) ~/ _inputSize;
      if (isFrontCamera) rx = rotW - 1 - rx;

      int srcX;
      int srcY;
      if (sensorOrientation == 90) {
        srcX = ry;
        srcY = camH - 1 - rx;
      } else if (sensorOrientation == 270) {
        srcX = camW - 1 - ry;
        srcY = rx;
      } else if (sensorOrientation == 180) {
        srcX = camW - 1 - rx;
        srcY = camH - 1 - ry;
      } else {
        srcX = rx;
        srcY = ry;
      }

      srcX = srcX.clamp(0, camW - 1);
      srcY = srcY.clamp(0, camH - 1);

      int r, g, b;
      if (isYuv) {
        final int yVal = yPlane[srcY * yRowStride + srcX];
        final int uvIdx = (srcY >> 1) * uvRowStride + (srcX >> 1) * uvPixelStride;
        final int uVal = uPlane[uvIdx];
        final int vVal = vPlane[uvIdx];

        r = (yVal + 1.370705 * (vVal - 128)).round().clamp(0, 255);
        g = (yVal - 0.337633 * (uVal - 128) - 0.698001 * (vVal - 128)).round().clamp(0, 255);
        b = (yVal + 1.732446 * (uVal - 128)).round().clamp(0, 255);
      } else {
        final int offset = srcY * yRowStride + srcX * 4;
        b = yPlane[offset];
        g = yPlane[offset + 1];
        r = yPlane[offset + 2];
      }

      return [quantizeChannel(r), quantizeChannel(g), quantizeChannel(b)];
    }

    List<double> pixelFloat(int tx, int ty) {
      int rx = (tx * rotW) ~/ _inputSize;
      final int ry = (ty * rotH) ~/ _inputSize;
      if (isFrontCamera) rx = rotW - 1 - rx;

      int srcX;
      int srcY;
      if (sensorOrientation == 90) {
        srcX = ry;
        srcY = camH - 1 - rx;
      } else if (sensorOrientation == 270) {
        srcX = camW - 1 - ry;
        srcY = rx;
      } else if (sensorOrientation == 180) {
        srcX = camW - 1 - rx;
        srcY = camH - 1 - ry;
      } else {
        srcX = rx;
        srcY = ry;
      }

      srcX = srcX.clamp(0, camW - 1);
      srcY = srcY.clamp(0, camH - 1);

      int r, g, b;
      if (isYuv) {
        final int yVal = yPlane[srcY * yRowStride + srcX];
        final int uvIdx = (srcY >> 1) * uvRowStride + (srcX >> 1) * uvPixelStride;
        final int uVal = uPlane[uvIdx];
        final int vVal = vPlane[uvIdx];

        r = (yVal + 1.370705 * (vVal - 128)).round().clamp(0, 255);
        g = (yVal - 0.337633 * (uVal - 128) - 0.698001 * (vVal - 128)).round().clamp(0, 255);
        b = (yVal + 1.732446 * (uVal - 128)).round().clamp(0, 255);
      } else {
        final int offset = srcY * yRowStride + srcX * 4;
        b = yPlane[offset];
        g = yPlane[offset + 1];
        r = yPlane[offset + 2];
      }

      return [r / 255.0, g / 255.0, b / 255.0];
    }

    if (isQuant) {
      return [
        List.generate(
          _inputSize,
          (ty) => List.generate(_inputSize, (tx) => pixelQuant(tx, ty), growable: false),
          growable: false,
        ),
      ];
    } else {
      return [
        List.generate(
          _inputSize,
          (ty) => List.generate(_inputSize, (tx) => pixelFloat(tx, ty), growable: false),
          growable: false,
        ),
      ];
    }
  }

  List<Detection> _decoderSortieYolo(
    List<List<double>> matrice,
    List<int> shape,
    double seuil,
  ) {
    final List<Detection> detections = [];
    final bool transpose = shape[1] < shape[2];
    final int nbBoites = transpose ? shape[2] : shape[1];
    final int nbCanaux = transpose ? shape[1] : shape[2];
    final int nbClasses = min(_labels.length, nbCanaux - 4);

    if (nbClasses <= 0) return detections;

    for (int i = 0; i < nbBoites; i++) {
      double maxScore = 0.0;
      int bestClassIdx = 0;

      for (int c = 0; c < nbClasses; c++) {
        final double score = transpose ? matrice[4 + c][i] : matrice[i][4 + c];
        if (score > maxScore) {
          maxScore = score;
          bestClassIdx = c;
        }
      }

      if (maxScore < seuil) continue;

      double cx = transpose ? matrice[0][i] : matrice[i][0];
      double cy = transpose ? matrice[1][i] : matrice[i][1];
      double w = transpose ? matrice[2][i] : matrice[i][2];
      double h = transpose ? matrice[3][i] : matrice[i][3];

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

  List<Detection> _decoderSortieSsd(
    List<List<double>> boxes,
    List<double> classes,
    List<double> scores,
    double seuil,
  ) {
    final List<Detection> detections = [];
    for (int i = 0; i < scores.length; i++) {
      if (scores[i] < seuil) continue;
      final int classIdx = classes[i].round();
      if (classIdx < 0 || classIdx >= _labels.length) continue;

      final double top = boxes[i][0].clamp(0.0, 1.0);
      final double left = boxes[i][1].clamp(0.0, 1.0);
      final double bottom = boxes[i][2].clamp(0.0, 1.0);
      final double right = boxes[i][3].clamp(0.0, 1.0);

      final String classId = _labels[classIdx];
      detections.add(
        Detection(
          idEquipement: classId,
          label: _nomsAffichage[classId] ?? classId,
          confidence: scores[i],
          boundingBox: Rect.fromLTWH(
            left,
            top,
            (right - left).clamp(0.0, 1.0),
            (bottom - top).clamp(0.0, 1.0),
          ),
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