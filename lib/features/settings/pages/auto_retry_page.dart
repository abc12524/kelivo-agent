import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/providers/settings_provider.dart';
import '../../../icons/lucide_adapter.dart';
import '../../../l10n/app_localizations.dart';
import '../../../shared/widgets/ios_form_text_field.dart';
import '../../../shared/widgets/ios_switch.dart';
import '../../../shared/widgets/ios_tactile.dart';
import '../../../theme/app_font_weights.dart';

class AutoRetryPage extends StatefulWidget {
  const AutoRetryPage({super.key});

  @override
  State<AutoRetryPage> createState() => _AutoRetryPageState();
}

class _AutoRetryPageState extends State<AutoRetryPage> {
  late final SettingsProvider _settings;
  late final TextEditingController _maxRetriesController;
  late final TextEditingController _baseDelayController;
  late final TextEditingController _maxDelayController;
  bool _enabled = false;

  @override
  void initState() {
    super.initState();
    _settings = context.read<SettingsProvider>();
    final options = _settings.autoRetryOptions;
    _enabled = options.enabled;
    _maxRetriesController = TextEditingController(
      text: '${options.maxRetries}',
    );
    _baseDelayController = TextEditingController(
      text: '${options.baseDelay.inSeconds}',
    );
    _maxDelayController = TextEditingController(
      text: '${options.maxDelay.inSeconds}',
    );
  }

  @override
  void dispose() {
    _flushNumbers();
    _maxRetriesController.dispose();
    _baseDelayController.dispose();
    _maxDelayController.dispose();
    super.dispose();
  }

  void _flushNumbers() {
    final maxRetries = int.tryParse(_maxRetriesController.text.trim());
    if (maxRetries != null) _settings.setAutoRetryMaxRetries(maxRetries);
    final baseDelay = int.tryParse(_baseDelayController.text.trim());
    if (baseDelay != null) {
      _settings.setAutoRetryBaseDelaySeconds(baseDelay);
    }
    final maxDelay = int.tryParse(_maxDelayController.text.trim());
    if (maxDelay != null) _settings.setAutoRetryMaxDelaySeconds(maxDelay);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        leading: Tooltip(
          message: l10n.settingsPageBackButton,
          child: _TactileIconButton(
            icon: Lucide.ArrowLeft,
            color: cs.onSurface,
            size: 22,
            onTap: () => Navigator.of(context).maybePop(),
          ),
        ),
        title: Text(l10n.settingsPageAutoRetry),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        children: [
          Text(
            l10n.autoRetryPageDescription,
            style: TextStyle(
              fontSize: 13,
              height: 1.4,
              color: cs.onSurface.withValues(alpha: 0.7),
            ),
          ),
          const SizedBox(height: 12),
          _sectionCard(
            context,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        l10n.autoRetryEnabledLabel,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: AppFontWeights.semibold,
                        ),
                      ),
                    ),
                    IosSwitch(
                      value: _enabled,
                      onChanged: (value) {
                        setState(() => _enabled = value);
                        _settings.setAutoRetryEnabled(value);
                      },
                    ),
                  ],
                ),
              ),
              _divider(context),
              IosFormTextField(
                label: l10n.autoRetryMaxRetriesLabel,
                controller: _maxRetriesController,
                inlineLabel: false,
                keyboardType: TextInputType.number,
                enabled: _enabled,
              ),
              _divider(context),
              IosFormTextField(
                label: l10n.autoRetryBaseDelayLabel,
                controller: _baseDelayController,
                inlineLabel: false,
                keyboardType: TextInputType.number,
                enabled: _enabled,
              ),
              _divider(context),
              IosFormTextField(
                label: l10n.autoRetryMaxDelayLabel,
                controller: _maxDelayController,
                inlineLabel: false,
                keyboardType: TextInputType.number,
                enabled: _enabled,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _sectionCard(BuildContext context, {required List<Widget> children}) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white10
            : Colors.white.withValues(alpha: 0.96),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: cs.outlineVariant.withValues(alpha: isDark ? 0.08 : 0.06),
          width: 0.6,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(children: children),
      ),
    );
  }

  Widget _divider(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Divider(
      height: 6,
      thickness: 0.6,
      indent: 12,
      endIndent: 12,
      color: cs.outlineVariant.withValues(alpha: 0.18),
    );
  }
}
