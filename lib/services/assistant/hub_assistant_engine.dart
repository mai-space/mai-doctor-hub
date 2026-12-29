import '../../l10n/l10n.dart';
import '../hub/hub_service.dart';
import 'assistant_engine.dart';

/// Assistent über das KI-Gateway des Familienservers (Gemma 4 auf dem
/// eigenen Server, Protokoll § 11). Nur wenn der Nutzer es in den
/// Einstellungen wählt: Frage und Akte-Auszug gehen dann im Klartext an den
/// eigenen Server und werden dort nicht gespeichert.
class HubAssistantEngine implements AssistantEngine {
  HubAssistantEngine(this._hub);

  final HubService Function() _hub;

  @override
  String get modelName => AppLocale.strings.hubAiModelName;

  @override
  String get downloadSize => '';

  @override
  Future<AssistantSupport> support() async {
    final hub = _hub();
    if (!hub.connected) {
      return AssistantUnsupported(AppLocale.strings.hubAiNotConnected);
    }
    await hub.refreshAi();
    if (!hub.aiAvailable) {
      return AssistantUnsupported(AppLocale.strings.hubAiNotAllowed);
    }
    return const AssistantSupported();
  }

  @override
  Future<bool> isInstalled() async => true;

  @override
  Stream<int> install() => const Stream.empty();

  @override
  void cancelInstall() {}

  @override
  Future<void> uninstall() async {}

  /// Server-Modelle haben größere Kontextfenster als Gemma auf dem Handy;
  /// trotzdem nur das Nötigste schicken.
  @override
  int get contextChars => 24000;

  @override
  Stream<String> answer({
    required String system,
    required String prompt,
  }) async* {
    yield await _hub().aiChat([
      {'role': 'system', 'content': system},
      {'role': 'user', 'content': prompt},
    ], maxTokens: 1024);
  }

  @override
  Future<String> complete({
    required String system,
    required String prompt,
    int maxTokens = 64,
  }) => _hub().aiChat([
    {'role': 'system', 'content': system},
    {'role': 'user', 'content': prompt},
  ], maxTokens: maxTokens);
}

/// Wählt je nach Einstellung Gemma auf dem Gerät oder den Familienserver.
class RoutedAssistantEngine implements AssistantEngine {
  RoutedAssistantEngine(this.local, this.remote, this.useRemote);

  final AssistantEngine local;
  final AssistantEngine remote;
  final bool Function() useRemote;

  AssistantEngine get _e => useRemote() ? remote : local;

  @override
  String get modelName => _e.modelName;
  @override
  String get downloadSize => _e.downloadSize;
  @override
  Future<AssistantSupport> support() => _e.support();
  @override
  Future<bool> isInstalled() => _e.isInstalled();
  @override
  Stream<int> install() => _e.install();
  @override
  void cancelInstall() => _e.cancelInstall();
  @override
  Future<void> uninstall() => _e.uninstall();
  @override
  int get contextChars => _e.contextChars;
  @override
  Stream<String> answer({required String system, required String prompt}) =>
      _e.answer(system: system, prompt: prompt);
  @override
  Future<String> complete({
    required String system,
    required String prompt,
    int maxTokens = 64,
  }) => _e.complete(system: system, prompt: prompt, maxTokens: maxTokens);
}
