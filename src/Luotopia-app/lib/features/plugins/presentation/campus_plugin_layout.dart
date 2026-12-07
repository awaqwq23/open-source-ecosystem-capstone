part of 'plugin_view_content.dart';

typedef _Style = ({Color seed, IconData icon, String name});

extension _CampusPluginLayout on _PluginViewContentState {
  _Style? get _appearance => switch (widget.pluginId) {
    'org.openwhu.meal-picker' => (
      seed: const Color(0xff945214),
      icon: Icons.restaurant_menu,
      name: '今天吃什么',
    ),
    'org.openwhu.campus-ledger' => (
      seed: const Color(0xff176c56),
      icon: Icons.account_balance_wallet_outlined,
      name: '校园记账',
    ),
    'org.openwhu.homework-list' => (
      seed: const Color(0xff704794),
      icon: Icons.assignment_outlined,
      name: '作业清单',
    ),
    'org.openwhu.timetable-free-time' => (
      seed: const Color(0xff295e98),
      icon: Icons.schedule_outlined,
      name: '课表空档',
    ),
    _ => null,
  };

  Widget _campusLayout(BuildContext context) {
    final style = _appearance!;
    final dark =
        ui.Theme.of(context).colorScheme.background.computeLuminance() < 0.4;
    final scheme = ColorScheme.fromSeed(
      seedColor: style.seed,
      brightness: dark ? Brightness.dark : Brightness.light,
    );
    final theme = ThemeData(
      colorScheme: scheme,
      useMaterial3: true,
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerLow,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
      ),
    );
    return Theme(
      data: theme,
      child: Material(
        type: MaterialType.transparency,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: Builder(
              builder: (context) {
                final nodes = widget.view.nodes;
                final ledger = style.name == '校园记账',
                    homework = style.name == '作业清单';
                final featured = nodes
                    .where(
                      (n) =>
                          n['type'] == 'text' &&
                          (ledger
                              ? ['summary', 'totals'].contains(n['id'])
                              : homework
                              ? n['id'] == 'empty'
                              : n['id'] == 'message'),
                    )
                    .firstOrNull;
                final text =
                    featured?['text'] as String? ??
                    (homework
                        ? (nodes.any((n) => n['id'] == 'new')
                              ? '按截止日期查看待交作业'
                              : '填写作业信息')
                        : '选择查询条件');
                final pieces = ledger && featured?['id'] == 'summary'
                    ? text.split(' · ')
                    : [text];
                final gaps = [
                  for (final n in nodes.where(
                    (n) =>
                        n['type'] == 'text' &&
                        n['id'].toString().startsWith('gaps_'),
                  ))
                    ...(n['text'] as String).split('\n'),
                ];
                final duration = nodes
                    .where((n) => n['id'] == 'minutes')
                    .firstOrNull;
                Widget gapTile(String line) => ListTile(
                  leading: Icon(Icons.access_time, color: scheme.primary),
                  title: Text(line),
                );
                final widgets = <Widget>[];
                Widget panel(Widget child) => Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: child,
                );
                Widget section(String title) => Text(
                  title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                );
                for (var i = 0; i < nodes.length; i++) {
                  final n = nodes[i], id = n['id'] as String;
                  if (identical(n, featured)) continue;
                  if (style.name == '今天吃什么' &&
                      n['type'] == 'toggle' &&
                      id != 'rotate') {
                    final choices = nodes
                        .where(
                          (item) =>
                              item['type'] == 'toggle' &&
                              item['id'] != 'rotate',
                        )
                        .toList();
                    if (id != choices.first['id']) continue;
                    widgets.add(
                      section(
                        '我的预选 · 已选 ${choices.where((item) => _values[item['id']] == true).length} 道',
                      ),
                    );
                    final groups = <String, List<Map<String, dynamic>>>{};
                    for (final item in choices) {
                      final parts = (item['label'] as String).split(' · ');
                      groups
                          .putIfAbsent(
                            parts.length == 3 ? parts[1] : '餐品',
                            () => [],
                          )
                          .add(item);
                    }
                    for (final group in groups.entries) {
                      widgets.add(
                        panel(
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              section(group.key),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                children: [
                                  for (final item in group.value)
                                    FilterChip(
                                      label: Text(
                                        (item['label'] as String).replaceFirst(
                                          ' · ${group.key} · ',
                                          '  ',
                                        ),
                                      ),
                                      selected: _values[item['id']] == true,
                                      onSelected: _busy
                                          ? null
                                          : (v) => _edit(
                                              () =>
                                                  _values[item['id']
                                                          as String] =
                                                      v,
                                            ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    }
                    continue;
                  }
                  if (id.startsWith('gaps_')) continue;
                  if (n['type'] == 'text' && id.startsWith('group_')) {
                    widgets.add(section(n['text'] as String));
                    continue;
                  }
                  if (n['type'] == 'text' && id.startsWith('task_')) {
                    final parts = (n['text'] as String).split('\n');
                    final next = i + 1 < nodes.length ? nodes[i + 1] : null;
                    final suffix = id.substring(5);
                    final action =
                        next?['type'] == 'button' &&
                            [
                              'done_$suffix',
                              'undo_$suffix',
                            ].contains(next?['id'])
                        ? next
                        : null;
                    if (action != null) i++;
                    widgets.add(
                      panel(
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    parts.first,
                                    style: theme.textTheme.titleMedium,
                                  ),
                                  if (parts.length > 1)
                                    Text(
                                      parts.skip(1).join('\n'),
                                      style: theme.textTheme.bodySmall,
                                    ),
                                ],
                              ),
                            ),
                            if (action != null)
                              IconButton(
                                tooltip: action['label'] as String,
                                onPressed: _busy
                                    ? null
                                    : () =>
                                          _submit(action['actionId'] as String),
                                icon: Icon(
                                  action['id'].toString().startsWith('undo')
                                      ? Icons.check_circle
                                      : Icons.radio_button_unchecked,
                                  color: scheme.primary,
                                ),
                              ),
                          ],
                        ),
                      ),
                    );
                    continue;
                  }
                  if (n['type'] == 'input' && (id == 'day' || id == 'due')) {
                    final c = _controllers[id]!;
                    widgets.add(
                      OutlinedButton.icon(
                        icon: const Icon(Icons.calendar_month_outlined),
                        label: Text(
                          '${id == 'day' ? '查询日期' : '截止日期'}　${c.text}',
                        ),
                        onPressed: _busy
                            ? null
                            : () async {
                                final current =
                                    DateTime.tryParse(c.text) ?? DateTime.now();
                                final date = await showDatePicker(
                                  context: context,
                                  initialDate: current,
                                  firstDate: DateTime(
                                    current.year < 1900 ? current.year : 1900,
                                  ),
                                  lastDate: DateTime(
                                    current.year > 2199 ? current.year : 2199,
                                    12,
                                    31,
                                  ),
                                );
                                if (date != null &&
                                    mounted &&
                                    identical(c, _controllers[id])) {
                                  _edit(
                                    () => c.text =
                                        '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}',
                                  );
                                }
                              },
                      ),
                    );
                    continue;
                  }
                  if (id == 'minutes' && n['type'] == 'number') {
                    final c = _controllers[id]!;
                    widgets.add(section('需要多长时间？'));
                    widgets.add(
                      ValueListenableBuilder<TextEditingValue>(
                        valueListenable: c,
                        builder: (_, value, _) => Wrap(
                          spacing: 8,
                          children: [
                            for (final v in [30, 60, 90])
                              ChoiceChip(
                                label: Text('$v 分钟'),
                                selected: value.text == '$v',
                                onSelected: _busy ? null : (_) => c.text = '$v',
                              ),
                          ],
                        ),
                      ),
                    );
                  }
                  if (ledger && id == 'amount' && n['type'] == 'input') {
                    widgets.add(
                      TextField(
                        key: const ValueKey('plugin-field-amount'),
                        controller: _controllers[id],
                        enabled: !_busy,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        style: theme.textTheme.headlineSmall,
                        decoration: const InputDecoration(
                          labelText: '支出金额',
                          prefixText: '¥  ',
                          hintText: '0.00',
                        ),
                      ),
                    );
                    continue;
                  }
                  if (id == 'category' && n['type'] == 'select') {
                    widgets.add(section('支出分类'));
                    widgets.add(
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          for (final option in n['options'] as List)
                            ChoiceChip(
                              label: Text(option['label'] as String),
                              selected: _values[id] == option['value'],
                              onSelected: _busy
                                  ? null
                                  : (_) => _edit(
                                      () => _values[id] = option['value'],
                                    ),
                            ),
                        ],
                      ),
                    );
                    continue;
                  }
                  if (n['type'] == 'button') {
                    final action = _busy
                        ? null
                        : () => _submit(n['actionId'] as String);
                    widgets.add(
                      n['style'] == 'primary'
                          ? FilledButton.icon(
                              onPressed: action,
                              icon: Icon(
                                id == 'query'
                                    ? Icons.search
                                    : id == 'new'
                                    ? Icons.add
                                    : Icons.check,
                              ),
                              label: Text(n['label'] as String),
                            )
                          : OutlinedButton(
                              onPressed: action,
                              child: Text(n['label'] as String),
                            ),
                    );
                    continue;
                  }
                  widgets.add(_node(n));
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: scheme.primaryContainer,
                        borderRadius: BorderRadius.circular(22),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                style.icon,
                                color: scheme.onPrimaryContainer,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  widget.view.title,
                                  style: theme.textTheme.labelLarge?.copyWith(
                                    color: scheme.onPrimaryContainer,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          for (final part in pieces)
                            Text(
                              part,
                              style:
                                  (part == pieces.first
                                          ? theme.textTheme.titleLarge
                                          : theme.textTheme.bodyLarge)
                                      ?.copyWith(
                                        color: scheme.onPrimaryContainer,
                                        fontWeight: part == pieces.first
                                            ? FontWeight.w700
                                            : FontWeight.normal,
                                      ),
                            ),
                        ],
                      ),
                    ),
                    if (gaps.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.only(top: 16),
                        child: section('查询结果 · 至少 ${duration?['value']} 分钟'),
                      ),
                      gapTile(gaps.first),
                      if (gaps.length > 1)
                        ExpansionTile(
                          title: Text('其余 ${gaps.length - 1} 段空档'),
                          children: [
                            for (final line in gaps.skip(1)) gapTile(line),
                          ],
                        ),
                    ],
                    for (final w in widgets)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: w,
                      ),
                    if (_error != null)
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          _error!,
                          style: TextStyle(color: scheme.error),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
