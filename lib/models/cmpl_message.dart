/// One entry of cmpl's .cmsg message file, e.g. an error or warning
/// pointing at a specific file and line.
class CmplMessage {
  final String type;
  final String file;
  final int line;
  final String description;

  const CmplMessage({
    required this.type,
    required this.file,
    required this.line,
    required this.description,
  });

  @override
  String toString() =>
      '$type in file <$file> at line $line : $description';
}
