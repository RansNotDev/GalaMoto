import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:galamoto/garage.dart';
import 'package:galamoto/backup.dart';

void main() {
  test(
    'new garage, saved settings, separate riders and backup identity',
    () async {
      final root = await Directory.systemTemp.createTemp('gala-test-');
      addTearDown(() => root.delete(recursive: true));
      final first = await Garage.openAt(root, 'one');
      expect(first.settings['lock'], isNull);
      first.settings['recording'] = 'Summary';
      await first.save();
      final reopened = await Garage.openAt(root, 'one');
      expect(reopened.settings['recording'], 'Summary');
      final other = await Garage.openAt(root, 'two');
      expect(other.settings, isEmpty);
      final bytes = await Backup.export(first, {'settings'}, '');
      await expectLater(Backup.read(bytes, '', 'two'), throwsFormatException);
      final data = await Backup.read(bytes, '', 'one');
      expect(data['settings']['recording'], 'Summary');
    },
  );
}
