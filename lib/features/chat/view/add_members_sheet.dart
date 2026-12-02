import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:attendance/core/widgets/app_feedback.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/chat/cubit/add_members_cubit.dart';
import 'package:attendance/features/chat/model/channel_model.dart';
import 'package:attendance/features/chat/service/chat_service.dart';
import 'package:attendance/features/tasks/service/tasks_service.dart';

class AddMembersSheet extends StatelessWidget {
  final String channelId;
  final UserModel requester;
  final ChannelModel channel;

  const AddMembersSheet({
    super.key,
    required this.channelId,
    required this.requester,
    required this.channel,
  });

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => AddMembersCubit(
        chatService: ChatService(),
        tasksService: TasksService(),
        channelId: channelId,
        requester: requester,
      ),
      child: const _AddMembersBody(),
    );
  }
}

class _AddMembersBody extends StatefulWidget {
  const _AddMembersBody();

  @override
  State<_AddMembersBody> createState() => _AddMembersBodyState();
}

class _AddMembersBodyState extends State<_AddMembersBody> {
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _searchCtrl.addListener(() {
      context.read<AddMembersCubit>().search(_searchCtrl.text);
      setState(() {}); // update suffix icon
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  // ─────────────────────────────────────────────
  // ROOT SHEET
  // ─────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Material(
      color: theme.colorScheme.surface,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.only(
            left: 16,
            right: 16,
            top: 12,
            bottom: MediaQuery.of(context).viewInsets.bottom + 16,
          ),
          child: BlocListener<AddMembersCubit, AddMembersState>(
            listener: (context, state) {
              if (state is AddMembersSuccess) {
                showAppSnack(
                  context,
                  '${state.count} members added',
                  kind: AppSnackKind.success,
                );
                Navigator.pop(context);
              }

              if (state is AddMembersError) {
                showAppSnack(context, state.message, kind: AppSnackKind.error);
              }
            },
            child: Column(
              children: [
                _handle(),

                const SizedBox(height: 12),

                _header(),

                const SizedBox(height: 12),

                _searchBar(),

                const SizedBox(height: 10),

                Expanded(child: _usersList()),

                _selectedBar(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ─────────────────────────────────────────────
  // HANDLE
  // ─────────────────────────────────────────────
  Widget _handle() {
    return Container(
      width: 42,
      height: 5,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.outline,
        borderRadius: BorderRadius.circular(20),
      ),
    );
  }

  // ─────────────────────────────────────────────
  // HEADER (FIXED WIDTH ISSUE HERE)
  // ─────────────────────────────────────────────
  Widget _header() {
    return BlocBuilder<AddMembersCubit, AddMembersState>(
      builder: (context, state) {
        final selected = state is AddMembersLoaded
            ? state.selectedIds.length
            : 0;
        final members = state is AddMembersLoaded
            ? state.currentMemberCount
            : 0;

        return Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Add Members',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  Text(
                    '$members members in channel',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),

            // ✅ FIX: NO INFINITE WIDTH CRASH
            SizedBox(
              width: 140,
              child: FilledButton.icon(
                onPressed: selected == 0
                    ? null
                    : () => context.read<AddMembersCubit>().addSelected(),
                icon: const Icon(Icons.person_add),
                label: Text('Add ($selected)'),
              ),
            ),
          ],
        );
      },
    );
  }

  // ─────────────────────────────────────────────
  // SEARCH (STICKY WHATSAPP STYLE)
  // ─────────────────────────────────────────────
  Widget _searchBar() {
    final scheme = Theme.of(context).colorScheme;
    return TextField(
      controller: _searchCtrl,
      decoration: InputDecoration(
        hintText: 'Search users...',
        prefixIcon: const Icon(Icons.search),
        filled: true,
        fillColor: scheme.surfaceContainerLow,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: scheme.outline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: scheme.outline),
        ),

        suffixIcon: _searchCtrl.text.isNotEmpty
            ? IconButton(
                icon: const Icon(Icons.close),
                onPressed: () {
                  _searchCtrl.clear();
                  context.read<AddMembersCubit>().search('');
                },
              )
            : null,
      ),
    );
  }

  // ─────────────────────────────────────────────
  // USERS LIST (SAFE + ANIMATED)
  // ─────────────────────────────────────────────
  Widget _usersList() {
    final scheme = Theme.of(context).colorScheme;
    return BlocBuilder<AddMembersCubit, AddMembersState>(
      builder: (context, state) {
        if (state is AddMembersLoading || state is AddMembersInitial) {
          return const Center(child: CircularProgressIndicator());
        }

        if (state is! AddMembersLoaded) return const SizedBox();

        final users = state.allAvailable;

        return ListView.builder(
          itemCount: users.length,
          itemBuilder: (context, i) {
            final u = users[i];
            final isSelected = state.selectedIds.contains(u.uid);

            return AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              margin: const EdgeInsets.symmetric(vertical: 6),
              decoration: BoxDecoration(
                color: isSelected ? scheme.primaryContainer : scheme.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: isSelected ? scheme.primary : scheme.outline,
                ),
              ),
              child: Material(
                type: MaterialType.transparency,
                child: ListTile(
                  onTap: () =>
                      context.read<AddMembersCubit>().toggleUser(u.uid),
                  leading: CircleAvatar(
                    backgroundColor: isSelected
                        ? scheme.primary
                        : scheme.surfaceContainerLow,
                    child: Text(
                      u.name[0].toUpperCase(),
                      style: TextStyle(
                        color: isSelected
                            ? scheme.onPrimary
                            : scheme.onSurfaceVariant,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  title: Text(u.name),
                  subtitle: Text('${u.department} • ${u.title}'),
                  trailing: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 200),
                    child: isSelected
                        ? Icon(Icons.check_circle, color: scheme.primary)
                        : Icon(
                            Icons.circle_outlined,
                            color: scheme.onSurfaceVariant,
                          ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  // ─────────────────────────────────────────────
  // SELECTED USERS BAR
  // ─────────────────────────────────────────────
  Widget _selectedBar() {
    final scheme = Theme.of(context).colorScheme;
    return BlocBuilder<AddMembersCubit, AddMembersState>(
      builder: (context, state) {
        if (state is! AddMembersLoaded || state.selectedIds.isEmpty) {
          return const SizedBox.shrink();
        }

        return SizedBox(
          height: 45,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: state.selectedIds.map((id) {
              final user = state.allAvailable.firstWhere((e) => e.uid == id);

              return Container(
                margin: const EdgeInsets.only(right: 8),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: scheme.primary,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  children: [
                    Text(user.name, style: TextStyle(color: scheme.onPrimary)),
                    const SizedBox(width: 6),
                    GestureDetector(
                      onTap: () =>
                          context.read<AddMembersCubit>().toggleUser(id),
                      child: Icon(
                        Icons.close,
                        size: 14,
                        color: scheme.onPrimary,
                      ),
                    ),
                  ],
                ),
              );
            }).toList(),
          ),
        );
      },
    );
  }
}
