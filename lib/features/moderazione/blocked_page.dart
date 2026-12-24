import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../shared/app_shell.dart' show ContentWidth;
import '../../shared/async_view.dart';
import '../../shared/member_photo.dart';
import '../../shared/ui.dart';
import '../chat/chat_repository.dart';
import '../lavagna/full_page.dart';
import '../rosa/member.dart';
import '../rosa/rosa_repository.dart';
import 'report_sheet.dart';

/// Le persone che ho bloccato, da Impostazioni, Account.
class BlockedMembersPage extends ConsumerWidget {
  const BlockedMembersPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final members = {
      for (final m in ref.watch(rosaProvider).value ?? const <Member>[])
        m.id: m,
    };
    return Scaffold(
      appBar: fullPageBar(context, title: 'PERSONE BLOCCATE'),
      body: ContentWidth(
        child: AsyncView(
          value: ref.watch(blockedMembersProvider),
          onRetry: () => ref.invalidate(blockedMembersProvider),
          data: (blocked) {
            String nameOf(String id) => members[id]?.displayName ?? 'Ex membro';
            final ids = blocked.toList()
              ..sort((a, b) => nameOf(a).compareTo(nameOf(b)));
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
              children: [
                Text(
                  ids.isEmpty
                      ? 'Non hai bloccato nessuno. Per farlo tieni premuto un suo '
                            'messaggio in chat, oppure apri la sua carta dalla Rosa '
                            'e tocca i tre puntini.'
                      : 'Non vedi i loro messaggi in chat e non te ne arrivano le '
                            'notifiche. Restano gli avvisi ufficiali del Direttivo.',
                  style: TextStyle(fontSize: 15, color: p.textSecondary),
                ),
                if (ids.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  AppCard(
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        for (final (i, id) in ids.indexed) ...[
                          if (i > 0) const Divider(height: 1, indent: 68),
                          _BlockedRow(
                            member: members[id],
                            name: nameOf(id),
                            onUnblock: () => setMemberBlocked(
                              context,
                              memberId: id,
                              name: nameOf(id),
                              blocked: false,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _BlockedRow extends StatelessWidget {
  const _BlockedRow({
    required this.member,
    required this.name,
    required this.onUnblock,
  });
  final Member? member;
  final String name;
  final VoidCallback onUnblock;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final who = member;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
      child: Row(
        children: [
          if (who != null) ...[
            MemberAvatar(member: who, radius: 20),
            const SizedBox(width: 14),
          ],
          Expanded(
            child: Text(
              name,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: p.text,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Semantics(
            label: 'Sblocca $name',
            button: true,
            onTap: onUnblock,
            excludeSemantics: true,
            child: TextButton(
              onPressed: onUnblock,
              child: const Text('Sblocca'),
            ),
          ),
        ],
      ),
    );
  }
}
