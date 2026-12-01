class ModeleIA {
  final int id;
  final String version;
  final String fichierTflite;
  final String fichierLabels;
  final String dateInstallation;
  final bool actif;

  ModeleIA({
    required this.id,
    required this.version,
    required this.fichierTflite,
    required this.fichierLabels,
    required this.dateInstallation,
    required this.actif,
  });

  factory ModeleIA.fromMap(Map<String, dynamic> map) {
    return ModeleIA(
      id: map['id'] as int,
      version: map['version'] as String,
      fichierTflite: map['fichier_tflite'] as String,
      fichierLabels: map['fichier_labels'] as String,
      dateInstallation: map['date_installation'] as String,
      actif: (map['actif'] as int) == 1,
    );
  }
}