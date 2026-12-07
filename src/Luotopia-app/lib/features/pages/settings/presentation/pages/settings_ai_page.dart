import 'package:flutter/material.dart';
import 'package:luotopia/features/openclaw/presentation/openclaw_settings_section.dart';
import 'package:luotopia/shared/presentation/widgets/app_bar_builder.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart' as ui;

class SettingsAiPage extends StatelessWidget {
  const SettingsAiPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ui.Scaffold(
      headers: [buildSecondaryAppBar(context, title: '小珞.bot')],
      child: const SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(0, 8, 0, 24),
        child: OpenClawSettingsSection(),
      ),
    );
  }
}
