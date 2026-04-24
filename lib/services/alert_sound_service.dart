// lib/services/alert_sound_service.dart
//
// ✅ FIXED: playAlert(AlertModel) — matches how alerts_screen calls it

import '../models/alert_model.dart';

class AlertSoundService {
  final double volume;
  bool _isPlaying = false;

  AlertSoundService({this.volume = 0.8});

  Future<void> playAlert(AlertModel alert) async {
    if (_isPlaying) return;
    _isPlaying = true;

    // 🔊 Priority-aware tone — integrate audioplayers package in production
    // e.g. await _player.play(AssetSource(alert.theme.fullSoundPath ?? 'sounds/default.mp3'));

    await Future.delayed(const Duration(milliseconds: 800));
    _isPlaying = false;
  }

  void stopAlert() => _isPlaying = false;

  void dispose() => _isPlaying = false;
}