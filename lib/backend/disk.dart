/// The files on the disk that belong to a project of the browser. A browser with the File System Access API (Chrome,
/// Edge) reads and writes files the user has chosen, the others only read them once.
library;

import 'dart:typed_data';

import 'bundle.dart';
import 'files.dart';

import 'disk_stub.dart' if (dart.library.js_interop) 'disk_web.dart' as impl;

/// files chosen by the user; [folder]: the folder they are in, if it was chosen
class Picked {
  final String name;
  final List<FolderFile> files;
  final Object? folder;
  const Picked(this.name, this.files, [this.folder]);
}

enum DiskResult {
  written,

  /// another program has changed the file, or there is one that does not belong to the project; it was left as it is
  changed,

  /// no place on the disk is known
  unplaced,
}

abstract class Disk {
  /// whether this browser writes files
  bool get writes;

  Future<Picked?> pickFiles(List<String> extensions);

  /// [write]: ask for the permission to write at once, the files are not listed then
  Future<Picked?> pickFolder({bool write = false});

  /// calls [f] with files or a folder the user drags into the window
  void onDrop(void Function(Picked chosen) f);

  /// project that already belongs to the chosen folder or file
  Future<String?> projectOf(Picked chosen);

  /// The files of the project [dir] have come from these places: name in the project -> chosen file.
  Future<void> link(
    String dir,
    Map<String, FolderFile> files, [
    Object? folder,
  ]);

  /// the project is kept in [folder] from now on
  Future<void> moveTo(String dir, Object folder);

  /// the user wants the project only in the browser
  Future<void> stayInBrowser(String dir);
  Future<bool> staysInBrowser(String dir);

  /// The project [dir] is kept in the bundle [name] from now on, in the file [handle] if the browser can write it. All
  /// its files are as in the bundle.
  Future<void> linkBundle(String dir, String name, [Object? handle]);

  /// name of the bundle of the project, null: none
  Future<String?> bundleOf(String dir);

  /// whether another program has changed the bundle
  Future<bool> bundleChanged(String dir);

  /// Writes the bundle; unplaced: the browser cannot do it.
  Future<DiskResult> writeBundle(
    String dir,
    Uint8List bytes, {
    bool force = false,
  });

  /// Place for a new file chosen by the user, in a browser that writes; null: none.
  Future<({String name, Object handle})?> pickNew(String name);
  Future<void> writeTo(Object handle, Uint8List bytes);

  /// file [name] of a chosen folder, null if there is none
  Future<Object?> fileIn(Object folder, String name, {bool create = false});
  Future<Uint8List> read(Object handle);

  /// name of the folder on the disk, null: none
  Future<String?> folderOf(String dir);

  /// whether there is a place for the file
  Future<bool> hasPlace(String dir, String name);

  /// Permission to write the files. The browser may ask the user, but only directly after a click.
  Future<bool> allow(String dir, Iterable<String> names);

  /// Copies the file from the browser to the disk. The old file stays until the new one is complete.
  Future<DiskResult> write(String dir, String name, {bool force = false});

  /// The user has got the file as it is in the browser now.
  Future<void> downloaded(String dir, String name);

  /// files in the browser that are newer than on the disk or than the last download
  Future<Set<String>> pending(String dir);

  /// Takes over changes other programs have made on the disk, as far as the browser allows it without a question.
  /// Files that are pending stay as they are, or all but them with [names].
  Future<void> pull(String dir, {Iterable<String>? names});

  Future<bool> exists(String dir, String name);

  /// Deletes the file on the disk for good, if the browser can write it, after [allow]. In a bundle only its entry is
  /// gone once the bundle is written.
  Future<void> delete(String dir, String name);

  /// Deletes the file of the bundle on the disk, as far as the browser can do it.
  Future<void> deleteBundle(String dir);

  /// the project [dir] is gone in the browser
  Future<void> forget(String dir);
}

Disk createDisk(ProjectFiles files) => impl.createDisk(files);
