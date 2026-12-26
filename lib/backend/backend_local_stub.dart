import 'backend.dart';

const supported = false;

Backend createLocalBackend() =>
    throw UnsupportedError('no local computing in the browser');
