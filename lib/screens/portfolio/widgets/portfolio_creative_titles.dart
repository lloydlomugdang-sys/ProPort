import 'package:flutter/material.dart';
import '../../../constants/app_colors.dart';
import '../../../services/api_client.dart';
import '../../../services/form_validation.dart';
import '../../../utils/haptics.dart';
import '../../../services/portfolio_scope.dart';
import '../../../services/portfolio_template.dart';
import '../models/portfolio_models.dart';

/// Optional student-authored text only. Institutional template rules are read-only.
class PortfolioCreativeTitlesDialog extends StatefulWidget {
  const PortfolioCreativeTitlesDialog({
    super.key,
    required this.portfolio,
    required this.template,
  });
  final PortfolioRecord portfolio;
  final PortfolioTemplate template;
  @override
  State<PortfolioCreativeTitlesDialog> createState() =>
      _PortfolioCreativeTitlesDialogState();
}

class _PortfolioCreativeTitlesDialogState
    extends State<PortfolioCreativeTitlesDialog> {
  late final _controllers = {
    for (final rule in widget.template.enabledSections.where(
      (s) => s.generateCreativeTitle,
    ))
      rule.key: TextEditingController(
        text: widget.portfolio.info.creativeTitles[rule.key] ?? '',
      ),
  };
  bool _saving = false;
  String? _error;
  String? _fieldError(String key) {
    final rule = widget.template.enabledSections.firstWhere(
      (s) => s.key == key,
    );
    return displayTextError(_controllers[key]!.text, '${rule.label} title');
  }

  Future<void> _save() async {
    if (_saving) return;
    final problem = _controllers.keys.map(_fieldError).nonNulls.firstOrNull;
    if (problem != null) {
      AppHaptics.error();
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final titles = Map<String, String>.of(
        widget.portfolio.info.creativeTitles,
      );
      for (final entry in _controllers.entries) {
        titles[entry.key] = entry.value.text.trim();
      }
      final saved = await PortfolioScope.of(
        context,
      ).saveCreativeTitles(widget.portfolio.id, titles);
      if (mounted) Navigator.pop(context, saved);
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error is ApiException
              ? error.message
              : 'Unable to save Creative Titles. Please retry.',
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: AlertDialog(
      title: const Text('Section Creative Titles'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Optional. One saved title becomes one page before that section. Leave blank to keep an existing uploaded Creative Title. Do not use both.',
            ),
            for (final rule in widget.template.enabledSections.where(
              (s) => s.generateCreativeTitle,
            ))
              TextField(
                key: ValueKey('creative-title-${rule.key}'),
                controller: _controllers[rule.key],
                maxLength: 200,
                enabled: !_saving,
                onChanged: (_) => setState(() => _error = null),
                decoration: InputDecoration(
                  labelText: rule.label,
                  alignLabelWithHint: true,
                  errorText: _fieldError(rule.key),
                  errorMaxLines: 2,
                ),
                maxLines: 2,
              ),
            if (_error != null)
              Text(
                _error!,
                key: const Key('creative-titles-error'),
                style: const TextStyle(color: AppColors.danger),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(_saving ? 'Saving...' : 'Save Creative Titles'),
        ),
      ],
    ),
  );
}
