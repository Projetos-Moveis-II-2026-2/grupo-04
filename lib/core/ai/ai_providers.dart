import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:olimpus/core/ai/ai_response_cache.dart';
import 'package:olimpus/core/providers.dart';

/// Cache local compartilhado para respostas de IA (sugestão de carga,
/// substituição de exercício, etc.), persistido em `SharedPreferences`.
final aiResponseCacheProvider = Provider<IAiResponseCache>((ref) {
  return SharedPreferencesAiResponseCache(ref.watch(sharedPreferencesProvider));
});
