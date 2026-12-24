import 'package:fl_clash/common/app_proxy/app_proxy_path.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_proxy_target_picker.dart';
import 'app_proxy_widgets.dart';

Future<AppProxyRule?> showManualAppRuleSheet({
  required BuildContext context,
  required bool isAndroid,
  AppProxyMode mode = AppProxyMode.rules,
  int? activeProfileId,
  List<ProfileTargetCatalog> catalogs = const [],
  String initialAppKey = '',
  AppProxyMatchMode? initialMatchMode,
}) => showFormSheet<AppProxyRule>(
  context: context,
  builder: (_) => _ManualAppRuleSheet(
    isAndroid: isAndroid,
    mode: mode,
    activeProfileId: activeProfileId,
    catalogs: catalogs,
    initialAppKey: initialAppKey,
    initialMatchMode: initialMatchMode,
  ),
);

class _ManualAppRuleSheet extends ConsumerStatefulWidget {
  const _ManualAppRuleSheet({
    required this.isAndroid,
    required this.mode,
    required this.activeProfileId,
    required this.catalogs,
    required this.initialAppKey,
    this.initialMatchMode,
  });

  final bool isAndroid;
  final AppProxyMode mode;
  final int? activeProfileId;
  final List<ProfileTargetCatalog> catalogs;
  final String initialAppKey;
  final AppProxyMatchMode? initialMatchMode;

  @override
  ConsumerState<_ManualAppRuleSheet> createState() =>
      _ManualAppRuleSheetState();
}

class _ManualAppRuleSheetState extends ConsumerState<_ManualAppRuleSheet> {
  static const _desktopMatchModes = [
    AppProxyMatchMode.exactPath,
    AppProxyMatchMode.directoryImage,
    AppProxyMatchMode.processName,
  ];

  late final TextEditingController _keyController;
  late final TextEditingController _labelController;
  late final TextEditingController _dirController;
  late AppProxyMatchMode _matchMode;
  var _target = AppProxyTarget.followTarget;
  String? _suggestedDir;
  String? _error;
  AppProxyRuleValidationIssue? _issue;
  var _dirEditedManually = false;

  @override
  void initState() {
    super.initState();
    final initialKey = widget.initialAppKey.trim();
    _suggestedDir = widget.isAndroid
        ? null
        : detectSuggestedMatchDir(initialKey);
    _matchMode = _initialMode(initialKey);
    final initialDir =
        !widget.isAndroid && _matchMode == AppProxyMatchMode.directoryImage
        ? (_suggestedDir ?? parentDirectoryOf(initialKey) ?? '')
        : '';
    _keyController = TextEditingController(text: widget.initialAppKey);
    _labelController = TextEditingController();
    _dirController = TextEditingController(text: initialDir);
  }

  AppProxyMatchMode _initialMode(String initialKey) {
    if (widget.isAndroid) return AppProxyMatchMode.packageName;
    final explicit = widget.initialMatchMode;
    if (explicit != null && explicit != AppProxyMatchMode.packageName) {
      return explicit;
    }
    if (_suggestedDir != null) return AppProxyMatchMode.directoryImage;
    return isWindowsPath(initialKey) || initialKey.startsWith('/')
        ? AppProxyMatchMode.exactPath
        : AppProxyMatchMode.processName;
  }

  @override
  void dispose() {
    _keyController.dispose();
    _labelController.dispose();
    _dirController.dispose();
    super.dispose();
  }

  void _handleKeyChanged(String value) {
    final suggested = widget.isAndroid
        ? null
        : detectSuggestedMatchDir(value.trim());
    setState(() {
      _suggestedDir = suggested;
      _error = null;
      _issue = null;
      if (!widget.isAndroid && !_dirEditedManually && suggested != null) {
        _matchMode = AppProxyMatchMode.directoryImage;
        _dirController.text = suggested;
      }
    });
  }

  Future<void> _handleBrowseExecutable() async {
    try {
      final file = await picker.pickerFile();
      final path = file?.path?.trim() ?? '';
      if (path.isEmpty || !mounted) return;
      final suggested = detectSuggestedMatchDir(path);
      setState(() {
        _keyController.text = path;
        if (_labelController.text.trim().isEmpty) {
          _labelController.text = imageNameOf(path);
        }
        _suggestedDir = suggested;
        _dirEditedManually = false;
        _error = null;
        _issue = null;
        _matchMode = suggested != null
            ? AppProxyMatchMode.directoryImage
            : AppProxyMatchMode.exactPath;
        _dirController.text = suggested ?? '';
      });
    } catch (error) {
      if (mounted) setState(() => _error = compactError(error));
    }
  }

  Future<void> _pickTarget() async {
    final picked = await showAppProxyTargetPicker(
      context: context,
      current: _target,
      activeProfileId: widget.activeProfileId,
    );
    if (picked != null && mounted) setState(() => _target = picked);
  }

  void _handleMatchModeChanged(AppProxyMatchMode mode) => setState(() {
    _matchMode = mode;
    _error = null;
    _issue = null;
    if (mode == AppProxyMatchMode.directoryImage &&
        _dirController.text.trim().isEmpty) {
      _dirController.text =
          _suggestedDir ?? parentDirectoryOf(_keyController.text) ?? '';
    }
  });

  void _setDirectory(String dir, {required bool manual}) => setState(() {
    _dirEditedManually = manual;
    _dirController.text = dir;
    _error = null;
    _issue = null;
  });

  void _handleSave() {
    final l = context.appLocalizations;
    final key = _keyController.text.trim();
    final label = _labelController.text.trim();
    final mode = widget.isAndroid ? AppProxyMatchMode.packageName : _matchMode;
    final rule = AppProxyRule(
      id: uniqueId,
      appKey: key,
      label: label.isEmpty
          ? (widget.isAndroid ? key : imageNameOf(key))
          : label,
      matchMode: mode,
      matchDirectory: mode == AppProxyMatchMode.directoryImage
          ? _dirController.text.trim()
          : null,
      target: widget.mode == AppProxyMode.blacklist
          ? AppProxyTarget.followTarget
          : _target,
    );
    final issue = validateAppProxyRule(rule, isAndroid: widget.isAndroid);
    if (issue == null) {
      Navigator.of(context).pop(rule);
      return;
    }
    setState(() {
      _issue = issue;
      _error = switch (issue) {
        AppProxyRuleValidationIssue.emptyAppKey => l.appProxyValidationEmptyKey,
        AppProxyRuleValidationIssue.invalidDirectory =>
          l.appProxyValidationInvalidDir,
        AppProxyRuleValidationIssue.invalidCustomRule =>
          l.appProxyValidationInvalidCustomRule,
      };
    });
  }

  Widget _buildMatchSection(AppLocalizations l) {
    final showDir = _matchMode == AppProxyMatchMode.directoryImage;
    final hints = <String>[
      if (_suggestedDir != null) l.appProxyVersionedDirHint,
      if (isWindowsAppsPath(_keyController.text)) l.appProxyWindowsAppsHint,
    ];
    final parentDir = parentDirectoryOf(_dirController.text);
    return generateSection(
      items: [
        ListItem<AppProxyMatchMode>.options(
          title: Text(l.appProxyMatchMode),
          options: _desktopMatchModes,
          value: _matchMode,
          textBuilder: (mode) => appProxyMatchModeLabel(l, mode),
          onChanged: _handleMatchModeChanged,
        ),
        if (showDir)
          FormRow(
            title: l.appProxyMatchDirectory,
            invalid: _issue == AppProxyRuleValidationIssue.invalidDirectory,
            trailing: FormRowTextField(
              controller: _dirController,
              autocorrect: false,
              onChanged: (v) => _setDirectory(v, manual: true),
            ),
          ),
        if (showDir)
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: context.listInsets.leading,
              vertical: 8,
            ),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                TonalButton(
                  size: TonalButtonSize.compact,
                  label: l.appProxyParentDirectory,
                  glyph: AppGlyphs.arrowUp,
                  onPressed: parentDir == null
                      ? null
                      : () => _setDirectory(parentDir, manual: true),
                ),
                TonalButton(
                  size: TonalButtonSize.compact,
                  label: l.appProxyResetDirectory,
                  glyph: AppGlyphs.reset,
                  onPressed: () => _setDirectory(
                    detectSuggestedMatchDir(_keyController.text) ??
                        parentDirectoryOf(_keyController.text) ??
                        '',
                    manual: false,
                  ),
                ),
              ],
            ),
          ),
      ],
      footer: hints.isEmpty ? null : hints.join('\n'),
      last: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final catalogs =
        ref.watch(appProxyCatalogsProvider).value ?? widget.catalogs;
    return FormPage(
      title: l.appProxyAddManually,
      saveLabel: l.add,
      error: _error,
      onSave: _handleSave,
      children: [
        generateSection(
          last: widget.isAndroid,
          items: [
            FormRow(
              title: l.appProxyAppKeyLabel,
              invalid: _issue == AppProxyRuleValidationIssue.emptyAppKey,
              trailing: FormRowTextField(
                controller: _keyController,
                autofocus: widget.initialAppKey.isEmpty,
                autocorrect: false,
                onChanged: _handleKeyChanged,
              ),
            ),
            FormRow(
              title: l.appProxyDisplayLabel,
              trailing: FormRowTextField(
                controller: _labelController,
                onChanged: (_) {},
              ),
            ),
            if (widget.mode != AppProxyMode.blacklist)
              DecorationListItem(
                title: Text(l.target),
                trailing: appProxyChevronValue(
                  context,
                  appProxyTargetDisplayLabel(
                    context,
                    _target,
                    activeProfileId: widget.activeProfileId,
                    catalogs: catalogs,
                  ),
                ),
                onPressed: _pickTarget,
              ),
            if (!widget.isAndroid)
              ListItem(
                leading: const GlyphIcon(AppGlyphs.importFile),
                title: Text(l.appProxyChooseExecutable),
                onTap: _handleBrowseExecutable,
              ),
          ],
        ),
        if (!widget.isAndroid) _buildMatchSection(l),
      ],
    );
  }
}
