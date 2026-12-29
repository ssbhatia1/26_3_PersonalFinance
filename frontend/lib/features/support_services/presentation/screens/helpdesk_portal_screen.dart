import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/sync/backend_sync_client.dart';
import '../../../../shared/providers/database_provider.dart';
import '../../../authentication/presentation/providers/auth_provider.dart';
import '../../data/repositories/remote_helpdesk_repository.dart';

class HelpdeskPortalScreen extends ConsumerStatefulWidget {
  const HelpdeskPortalScreen({super.key});

  @override
  ConsumerState<HelpdeskPortalScreen> createState() =>
      _HelpdeskPortalScreenState();
}

class _HelpdeskPortalScreenState extends ConsumerState<HelpdeskPortalScreen> {
  bool _loading = true;
  bool _linked = false;
  bool _isAgent = false;
  bool _isAdmin = false;
  bool _showAgentQueue = false;
  String? _error;
  String _notificationState = 'unknown';
  Map<String, dynamic>? _slaReport;
  List<Map<String, dynamic>> _tickets = const [];
  List<Map<String, dynamic>> _agentTickets = const [];
  List<Map<String, dynamic>> _categories = const [];
  List<Map<String, dynamic>> _assignees = const [];
  List<Map<String, dynamic>> _agents = const [];
  List<Map<String, dynamic>> _policies = const [];
  List<Map<String, dynamic>> _escalationRules = const [];

  String? get _ownerId => ref.read(authProvider).user?.id;
  RemoteHelpdeskRepository get _repository =>
      ref.read(remoteHelpdeskRepositoryProvider);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  Future<void> _refresh() async {
    final ownerId = _ownerId;
    if (ownerId == null) {
      setState(() {
        _loading = false;
        _error = 'Sign in to use the support portal.';
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final client = await _repository.clientForOwner(ownerId);
      if (client == null) {
        if (!mounted) return;
        setState(() {
          _linked = false;
          _loading = false;
        });
        return;
      }
      final ticketsResponse = await _repository.listTickets(ownerId);
      final categories = await client.supportCategories();
      final provider = await client.supportNotificationProviderStatus();
      final agentTickets = <Map<String, dynamic>>[];
      var isAgent = false;
      var isAdmin = false;
      Map<String, dynamic>? slaReport;
      var assignees = <Map<String, dynamic>>[];
      var agents = <Map<String, dynamic>>[];
      var policies = <Map<String, dynamic>>[];
      var escalationRules = <Map<String, dynamic>>[];
      try {
        final response = await _repository.listAgentTickets(ownerId);
        final page = Map<String, dynamic>.from(response);
        final content = page['content'];
        if (content is List) {
          agentTickets.addAll(
            content.map((item) => Map<String, dynamic>.from(item as Map)),
          );
        }
        isAgent = true;
        assignees = await _repository.supportAssignees(ownerId);
        try {
          slaReport = await _repository.slaReport(ownerId);
          isAdmin = true;
          agents = await _repository.supportAgents(ownerId);
          policies = await _repository.slaPolicies(ownerId);
          escalationRules = await _repository.slaEscalationRules(ownerId);
        } on SyncHttpException catch (error) {
          if (!error.isForbidden) rethrow;
        }
      } on SyncHttpException catch (error) {
        if (!error.isForbidden) rethrow;
      }
      final content = Map<String, dynamic>.from(ticketsResponse)['content'];
      if (!mounted) return;
      setState(() {
        _linked = true;
        _loading = false;
        _tickets = content is List
            ? content
                  .map((item) => Map<String, dynamic>.from(item as Map))
                  .toList()
            : const [];
        _categories = categories;
        _notificationState = (provider['status'] as String?) ?? 'unknown';
        _agentTickets = agentTickets;
        _isAgent = isAgent;
        _isAdmin = isAdmin;
        _slaReport = slaReport;
        _assignees = assignees;
        _agents = agents;
        _policies = policies;
        _escalationRules = escalationRules;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = _displayError(error);
      });
    }
  }

  String _displayError(Object error) {
    if (error is SyncHttpException) {
      if (error.isUnauthorized) {
        return 'Backend sign-in expired. Reconnect your account and retry.';
      }
      if (error.isRetryable) {
        return 'Support service is temporarily unavailable. Please retry.';
      }
      return error.serverMessage ??
          'Support request failed (${error.statusCode}).';
    }
    return error.toString();
  }

  Future<void> _createTicket() async {
    final ownerId = _ownerId;
    if (ownerId == null) return;
    final subject = TextEditingController();
    final message = TextEditingController();
    final categories = _categories;
    String category = categories.isEmpty
        ? 'other'
        : (categories.first['key'] as String? ?? 'other');
    bool includeDiagnostics = false;
    final shouldCreate = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Create support ticket'),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: subject,
                    maxLength: 160,
                    decoration: const InputDecoration(labelText: 'Subject'),
                  ),
                  DropdownButtonFormField<String>(
                    value: category,
                    decoration: const InputDecoration(labelText: 'Category'),
                    items: categories
                        .map(
                          (item) => DropdownMenuItem<String>(
                            value: item['key'] as String,
                            child: Text(item['label'] as String),
                          ),
                        )
                        .toList(),
                    onChanged: (value) {
                      if (value != null) {
                        setDialogState(() => category = value);
                      }
                    },
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: message,
                    maxLength: 10000,
                    maxLines: 5,
                    decoration: const InputDecoration(
                      labelText: 'How can we help?',
                      alignLabelWithHint: true,
                    ),
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: includeDiagnostics,
                    title: const Text('Include sanitized diagnostics'),
                    subtitle: const Text(
                      'Optional. Only allowlisted counts and integrity values are sent.',
                    ),
                    onChanged: (value) => setDialogState(
                      () => includeDiagnostics = value ?? false,
                    ),
                  ),
                  const Text(
                    'A remote ticket is created only while connected. This action is not queued offline.',
                    style: TextStyle(fontSize: 12),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Submit ticket'),
            ),
          ],
        ),
      ),
    );
    if (shouldCreate != true) {
      subject.dispose();
      message.dispose();
      return;
    }
    if (subject.text.trim().isEmpty || message.text.trim().isEmpty) {
      _showMessage('Subject and message are required.');
      return;
    }
    try {
      await _repository.createTicket(
        ownerId: ownerId,
        subject: subject.text.trim(),
        category: category,
        message: message.text.trim(),
        includeDiagnostics: includeDiagnostics,
      );
      await _refresh();
      if (mounted) _showMessage('Support ticket created.');
    } catch (error) {
      if (mounted) _showMessage(_displayError(error));
    } finally {
      subject.dispose();
      message.dispose();
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final tickets = _showAgentQueue ? _agentTickets : _tickets;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Helpdesk'),
        actions: [
          IconButton(
            tooltip: 'Refresh tickets',
            onPressed: _loading ? null : _refresh,
            icon: const Icon(Icons.refresh),
          ),
          if (_linked)
            IconButton(
              tooltip: 'Create support ticket',
              onPressed: _createTicket,
              icon: const Icon(Icons.add_comment_outlined),
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : !_linked
          ? _notLinkedState()
          : RefreshIndicator(
              onRefresh: _refresh,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  _notificationNotice(),
                  if (_error != null) _errorCard(_error!),
                  if (_isAdmin && _slaReport != null) _slaOverview(),
                  if (_isAdmin) _adminTools(),
                  if (_isAgent)
                    SegmentedButton<bool>(
                      segments: const [
                        ButtonSegment(value: false, label: Text('My tickets')),
                        ButtonSegment(value: true, label: Text('Agent queue')),
                      ],
                      selected: {_showAgentQueue},
                      onSelectionChanged: (value) {
                        setState(() => _showAgentQueue = value.first);
                      },
                    ),
                  const SizedBox(height: 12),
                  if (tickets.isEmpty)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text(
                          _showAgentQueue
                              ? 'No tickets are assigned to you or waiting for assignment.'
                              : 'No remote tickets yet. Create a ticket when you need help.',
                        ),
                      ),
                    )
                  else
                    for (final ticket in tickets)
                      _ticketTile(ticket, agentMode: _showAgentQueue),
                ],
              ),
            ),
    );
  }

  Widget _notLinkedState() => ListView(
    padding: const EdgeInsets.all(20),
    children: [
      const Icon(Icons.cloud_off_outlined, size: 44),
      const SizedBox(height: 12),
      const Text(
        'Live helpdesk is not connected',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
      ),
      const SizedBox(height: 8),
      const Text(
        'Your local support drafts remain available in Support & Diagnostics. Remote tickets are not queued while offline or unlinked.',
        textAlign: TextAlign.center,
      ),
      if (_error != null) ...[const SizedBox(height: 12), _errorCard(_error!)],
      const SizedBox(height: 16),
      Center(
        child: OutlinedButton.icon(
          onPressed: _refresh,
          icon: const Icon(Icons.refresh),
          label: const Text('Check connection'),
        ),
      ),
    ],
  );

  Widget _notificationNotice() => Card(
    child: ListTile(
      leading: Icon(
        _notificationState == 'unconfigured'
            ? Icons.notifications_off_outlined
            : Icons.notifications_active_outlined,
      ),
      title: Text(
        _notificationState == 'unconfigured'
            ? 'External notifications are not configured'
            : 'Notification status: $_notificationState',
      ),
      subtitle: const Text(
        'Ticket events are recorded on the service; no email, push, or SMS delivery is claimed.',
      ),
    ),
  );

  Widget _slaOverview() {
    final report = _slaReport!;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Wrap(
          spacing: 18,
          runSpacing: 8,
          children: [
            Text('Tickets: ${report['totalTickets'] ?? 0}'),
            Text('Overdue: ${report['openOverdueTickets'] ?? 0}'),
            Text('Escalated: ${report['escalatedTickets'] ?? 0}'),
            Text('Response breaches: ${report['firstResponseBreaches'] ?? 0}'),
            Text('Resolution breaches: ${report['resolutionBreaches'] ?? 0}'),
            const Text(
              'Targets are internal configuration, not service guarantees.',
            ),
          ],
        ),
      ),
    );
  }

  Widget _adminTools() => Card(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          OutlinedButton.icon(
            onPressed: _manageAgents,
            icon: const Icon(Icons.manage_accounts_outlined),
            label: const Text('Add support agent'),
          ),
          OutlinedButton.icon(
            onPressed: _viewAgents,
            icon: const Icon(Icons.people_outline),
            label: const Text('View support agents'),
          ),
          OutlinedButton.icon(
            onPressed: _manageSlaPolicies,
            icon: const Icon(Icons.schedule_outlined),
            label: const Text('Configure SLA targets'),
          ),
          OutlinedButton.icon(
            onPressed: _manageEscalationRules,
            icon: const Icon(Icons.trending_up),
            label: const Text('Configure escalation rules'),
          ),
          OutlinedButton.icon(
            onPressed: _manageHolidays,
            icon: const Icon(Icons.event_busy_outlined),
            label: const Text('Manage holidays'),
          ),
        ],
      ),
    ),
  );

  Future<void> _manageAgents() async {
    final owner = _ownerId;
    if (owner == null) return;
    final userId = TextEditingController();
    String role = 'agent';
    final grant = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Grant support access'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: userId,
                decoration: const InputDecoration(
                  labelText: 'Existing user ID',
                ),
              ),
              DropdownButtonFormField<String>(
                value: role,
                items: const [
                  DropdownMenuItem(value: 'agent', child: Text('Agent')),
                  DropdownMenuItem(
                    value: 'admin',
                    child: Text('Administrator'),
                  ),
                ],
                onChanged: (value) {
                  if (value != null) setDialogState(() => role = value);
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Grant access'),
            ),
          ],
        ),
      ),
    );
    if (grant != true) {
      userId.dispose();
      return;
    }
    try {
      await _repository.upsertAgent(owner, userId.text.trim(), {
        'userId': userId.text.trim(),
        'role': role,
        'active': true,
      });
      await _refresh();
    } catch (error) {
      if (mounted) _showMessage(_displayError(error));
    } finally {
      userId.dispose();
    }
    await _viewAgents();
  }

  Future<void> _viewAgents() async {
    final owner = _ownerId;
    if (owner == null) return;
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Active support agents'),
        content: SizedBox(
          width: 460,
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final agent in _agents)
                ListTile(
                  title: Text(
                    agent['fullName'] as String? ?? agent['userId'] as String,
                  ),
                  subtitle: Text('${agent['userId']} · ${agent['role']}'),
                  trailing: Switch(
                    value: agent['active'] as bool? ?? false,
                    onChanged: (active) async {
                      try {
                        await _repository
                            .upsertAgent(owner, agent['userId'] as String, {
                              'userId': agent['userId'],
                              'role': agent['role'],
                              'active': active,
                            });
                        await _refresh();
                      } catch (error) {
                        if (mounted) _showMessage(_displayError(error));
                      }
                    },
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  Future<void> _manageSlaPolicies() async {
    if (_policies.isEmpty) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Configured internal SLA targets'),
        content: SizedBox(
          width: 500,
          child: ListView(
            shrinkWrap: true,
            children: [
              const Text(
                'These are configurable operational targets, not guaranteed service commitments.',
              ),
              for (final policy in _policies)
                ListTile(
                  title: Text((policy['priority'] as String).toUpperCase()),
                  subtitle: Text(
                    'First response ${policy['firstResponseMinutes']} min · '
                    'Resolution ${policy['resolutionMinutes']} min · '
                    '${policy['timezoneId']}',
                  ),
                  trailing: const Icon(Icons.edit_outlined),
                  onTap: () => _editSlaPolicy(policy),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  Future<void> _manageEscalationRules() async {
    final selected = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('SLA escalation rules'),
        content: SizedBox(
          width: 460,
          child: _escalationRules.isEmpty
              ? const Text('No escalation rules are configured.')
              : ListView(
                  shrinkWrap: true,
                  children: [
                    const Text(
                      'Rules use business minutes overdue. They are internal operating settings, not service commitments.',
                    ),
                    for (final rule in _escalationRules)
                      ListTile(
                        title: Text(
                          '${rule['priority']} · Level ${rule['level']}',
                        ),
                        subtitle: Text(
                          '${rule['overdueBusinessMinutes']} minutes · '
                          '${rule['enabled'] == true ? 'enabled' : 'disabled'}'
                          '${rule['targetAgentId'] == null ? '' : ' · ${rule['targetAgentId']}'}',
                        ),
                        trailing: const Icon(Icons.edit_outlined),
                        onTap: () => Navigator.pop(context, {'rule': rule}),
                      ),
                  ],
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, {'add': true}),
            child: const Text('Add level'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Done'),
          ),
        ],
      ),
    );
    if (!mounted || selected == null) return;
    if (selected['add'] == true) {
      final priority = await showDialog<String>(
        context: context,
        builder: (context) => SimpleDialog(
          title: const Text('Choose priority'),
          children: [
            for (final priority in const ['low', 'normal', 'high', 'urgent'])
              SimpleDialogOption(
                onPressed: () => Navigator.pop(context, priority),
                child: Text(priority.toUpperCase()),
              ),
          ],
        ),
      );
      if (!mounted || priority == null) return;
      await _editEscalationRule(null, priority: priority);
    } else {
      final rule = Map<String, dynamic>.from(selected['rule'] as Map);
      await _editEscalationRule(rule, priority: rule['priority'] as String);
    }
  }

  Future<void> _editEscalationRule(
    Map<String, dynamic>? rule, {
    required String priority,
  }) async {
    final owner = _ownerId;
    if (owner == null) return;
    final levels = _escalationRules
        .where((item) => item['priority'] == priority)
        .map((item) => item['level'] as int)
        .toList();
    final levelController = TextEditingController(
      text:
          '${rule?['level'] ?? (levels.isEmpty ? 1 : levels.reduce((a, b) => a > b ? a : b) + 1)}',
    );
    final overdueController = TextEditingController(
      text: '${rule?['overdueBusinessMinutes'] ?? 60}',
    );
    final targetController = TextEditingController(
      text: (rule?['targetAgentId'] as String?) ?? '',
    );
    var enabled = rule?['enabled'] as bool? ?? true;
    final shouldSave = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(
            '${rule == null ? 'Add' : 'Edit'} $priority escalation rule',
          ),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (rule == null)
                  TextField(
                    controller: levelController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Escalation level (1-10)',
                    ),
                  ),
                TextField(
                  controller: overdueController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Overdue business minutes',
                  ),
                ),
                TextField(
                  controller: targetController,
                  decoration: const InputDecoration(
                    labelText: 'Target support agent ID (optional)',
                  ),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Enabled'),
                  value: enabled,
                  onChanged: (value) => setDialogState(() => enabled = value),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    final level = int.tryParse(levelController.text);
    final overdue = int.tryParse(overdueController.text);
    final target = targetController.text.trim();
    levelController.dispose();
    overdueController.dispose();
    targetController.dispose();
    if (shouldSave != true) return;
    if (level == null ||
        level < 1 ||
        level > 10 ||
        overdue == null ||
        overdue < 0) {
      _showMessage('Escalation level or overdue business minutes are invalid.');
      return;
    }
    try {
      await _repository.updateSlaEscalationRule(owner, priority, level, {
        'overdueBusinessMinutes': overdue,
        'targetAgentId': target.isEmpty ? null : target,
        'enabled': enabled,
      });
      await _refresh();
      if (mounted) _showMessage('Escalation rule updated.');
    } catch (error) {
      if (mounted) _showMessage(_displayError(error));
    }
  }

  Future<void> _manageHolidays() async {
    final owner = _ownerId;
    if (owner == null) return;
    final date = TextEditingController();
    final name = TextEditingController();
    var holidays = await _repository.slaHolidays(owner);
    if (!mounted) {
      date.dispose();
      name.dispose();
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Business holiday calendar'),
          content: SizedBox(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: date,
                        decoration: const InputDecoration(
                          labelText: 'Date (YYYY-MM-DD)',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: name,
                        decoration: const InputDecoration(labelText: 'Name'),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Save holiday',
                      icon: const Icon(Icons.add),
                      onPressed: () async {
                        try {
                          await _repository.putSlaHoliday(
                            owner,
                            date.text.trim(),
                            name.text.trim(),
                          );
                          final updated = await _repository.slaHolidays(owner);
                          setDialogState(() => holidays = updated);
                          date.clear();
                          name.clear();
                        } catch (error) {
                          if (mounted) _showMessage(_displayError(error));
                        }
                      },
                    ),
                  ],
                ),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final holiday in holidays)
                        ListTile(
                          title: Text(holiday['date'] as String),
                          subtitle: Text(holiday['name'] as String),
                          trailing: IconButton(
                            tooltip: 'Remove holiday',
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () async {
                              try {
                                await _repository.deleteSlaHoliday(
                                  owner,
                                  holiday['date'] as String,
                                );
                                final updated = await _repository.slaHolidays(
                                  owner,
                                );
                                setDialogState(() => holidays = updated);
                              } catch (error) {
                                if (mounted) _showMessage(_displayError(error));
                              }
                            },
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Done'),
            ),
          ],
        ),
      ),
    );
    date.dispose();
    name.dispose();
  }

  Future<void> _editSlaPolicy(Map<String, dynamic> policy) async {
    final owner = _ownerId;
    if (owner == null) return;
    final firstResponse = TextEditingController(
      text: '${policy['firstResponseMinutes']}',
    );
    final resolution = TextEditingController(
      text: '${policy['resolutionMinutes']}',
    );
    final timezone = TextEditingController(text: '${policy['timezoneId']}');
    final businessStart = TextEditingController(
      text: '${policy['businessStart']}',
    );
    final businessEnd = TextEditingController(text: '${policy['businessEnd']}');
    final businessDays = TextEditingController(
      text: '${policy['businessDaysMask']}',
    );
    final escalationAfter = TextEditingController(
      text: '${policy['escalationAfterMinutes']}',
    );
    final escalationTarget = TextEditingController(
      text: (policy['escalationTargetAgentId'] as String?) ?? '',
    );
    final shouldSave = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Edit ${policy['priority']} target'),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: firstResponse,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'First response (business minutes)',
                  ),
                ),
                TextField(
                  controller: resolution,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Resolution (business minutes)',
                  ),
                ),
                TextField(
                  controller: timezone,
                  decoration: const InputDecoration(
                    labelText: 'IANA time zone',
                  ),
                ),
                TextField(
                  controller: businessStart,
                  decoration: const InputDecoration(
                    labelText: 'Business start (HH:mm:ss)',
                  ),
                ),
                TextField(
                  controller: businessEnd,
                  decoration: const InputDecoration(
                    labelText: 'Business end (HH:mm:ss)',
                  ),
                ),
                TextField(
                  controller: businessDays,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Business-day bit mask (Mon=1, Sun=64)',
                  ),
                ),
                TextField(
                  controller: escalationAfter,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Escalate after (business minutes)',
                  ),
                ),
                TextField(
                  controller: escalationTarget,
                  decoration: const InputDecoration(
                    labelText: 'Escalation target agent ID (optional)',
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    final first = int.tryParse(firstResponse.text);
    final resolve = int.tryParse(resolution.text);
    final daysMask = int.tryParse(businessDays.text);
    final escalationMinutes = int.tryParse(escalationAfter.text);
    final timezoneValue = timezone.text.trim();
    final businessStartValue = businessStart.text.trim();
    final businessEndValue = businessEnd.text.trim();
    final escalationTargetValue = escalationTarget.text.trim();
    firstResponse.dispose();
    resolution.dispose();
    timezone.dispose();
    businessStart.dispose();
    businessEnd.dispose();
    businessDays.dispose();
    escalationAfter.dispose();
    escalationTarget.dispose();
    if (shouldSave != true) return;
    if (first == null ||
        resolve == null ||
        daysMask == null ||
        escalationMinutes == null ||
        first <= 0 ||
        resolve <= 0 ||
        daysMask < 1 ||
        daysMask > 127 ||
        escalationMinutes < 0 ||
        timezoneValue.isEmpty ||
        businessStartValue.isEmpty ||
        businessEndValue.isEmpty) {
      _showMessage(
        'SLA values are invalid. Minutes and day mask must be valid whole numbers.',
      );
      return;
    }
    try {
      final body = {
        'firstResponseMinutes': first,
        'resolutionMinutes': resolve,
        'timezoneId': timezoneValue,
        'businessStart': businessStartValue,
        'businessEnd': businessEndValue,
        'businessDaysMask': daysMask,
        'escalationAfterMinutes': escalationMinutes,
        'escalationTargetAgentId': escalationTargetValue.isEmpty
            ? null
            : escalationTargetValue,
      };
      await _repository.updateSlaPolicy(
        owner,
        policy['priority'] as String,
        body,
      );
      await _refresh();
      if (mounted) _showMessage('SLA target updated.');
    } catch (error) {
      if (mounted) _showMessage(_displayError(error));
    }
  }

  Widget _errorCard(String message) => Card(
    color: Theme.of(context).colorScheme.errorContainer,
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Text(
        message,
        style: TextStyle(color: Theme.of(context).colorScheme.onErrorContainer),
      ),
    ),
  );

  Widget _ticketTile(Map<String, dynamic> ticket, {required bool agentMode}) {
    final id = ticket['id'] as String;
    return Card(
      child: ListTile(
        leading: CircleAvatar(
          child: Text(
            (ticket['priority'] as String? ?? 'n')
                .substring(0, 1)
                .toUpperCase(),
          ),
        ),
        title: Text(ticket['subject'] as String? ?? 'Support ticket'),
        subtitle: Text(
          '${ticket['category']} · ${ticket['status']} · ${ticket['priority']}'
          '${ticket['firstResponseOverdue'] == true || ticket['resolutionOverdue'] == true ? ' · SLA overdue' : ''}',
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () async {
          await Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => HelpdeskTicketScreen(
                ticketId: id,
                agentMode: agentMode,
                assignees: _assignees,
              ),
            ),
          );
          await _refresh();
        },
      ),
    );
  }
}

class HelpdeskTicketScreen extends ConsumerStatefulWidget {
  final String ticketId;
  final bool agentMode;
  final List<Map<String, dynamic>> assignees;

  const HelpdeskTicketScreen({
    super.key,
    required this.ticketId,
    this.agentMode = false,
    this.assignees = const [],
  });

  @override
  ConsumerState<HelpdeskTicketScreen> createState() =>
      _HelpdeskTicketScreenState();
}

class _HelpdeskTicketScreenState extends ConsumerState<HelpdeskTicketScreen> {
  bool _loading = true;
  bool _busy = false;
  bool _internalNote = false;
  String? _error;
  Map<String, dynamic>? _details;
  final TextEditingController _reply = TextEditingController();

  String? get _ownerId => ref.read(authProvider).user?.id;
  RemoteHelpdeskRepository get _repository =>
      ref.read(remoteHelpdeskRepositoryProvider);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _reply.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final owner = _ownerId;
    if (owner == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await _repository.loadTicket(
        owner,
        widget.ticketId,
        agentMode: widget.agentMode,
      );
      if (!mounted) return;
      setState(() {
        _details = result;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.toString();
      });
    }
  }

  Future<void> _sendReply() async {
    final owner = _ownerId;
    if (owner == null || _reply.text.trim().isEmpty) return;
    setState(() => _busy = true);
    try {
      if (widget.agentMode) {
        await _repository.agentReply(
          owner,
          widget.ticketId,
          message: _reply.text.trim(),
          visibility: _internalNote ? 'internal' : 'public',
        );
      } else {
        await _repository.reply(owner, widget.ticketId, _reply.text.trim());
      }
      _reply.clear();
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _updateTicket(Map<String, dynamic> update) async {
    final owner = _ownerId;
    if (owner == null) return;
    try {
      await _repository.updateAgentTicket(owner, widget.ticketId, update);
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  Future<void> _claimTicket() async {
    final owner = _ownerId;
    if (owner == null) return;
    try {
      final remoteId = await _repository.remoteOwnerId(owner);
      await _updateTicket({'assignedAgentId': remoteId});
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  Future<void> _upload() async {
    final owner = _ownerId;
    if (owner == null) return;
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png', 'txt'],
      );
      if (files.isEmpty) return;
      final file = files.first;
      final bytes = await file.readAsBytes();
      await _repository.uploadAttachment(
        owner,
        widget.ticketId,
        file.name,
        bytes,
      );
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  Future<void> _download(Map<String, dynamic> attachment) async {
    final owner = _ownerId;
    if (owner == null) return;
    try {
      final bytes = await _repository.downloadAttachment(
        owner,
        widget.ticketId,
        attachment['id'] as String,
      );
      final name = attachment['fileName'] as String;
      await FilePicker.saveFile(
        dialogTitle: 'Save support attachment',
        fileName: name,
        bytes: Uint8List.fromList(bytes),
        type: FileType.custom,
        allowedExtensions: [name.split('.').last],
      );
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final ticket = _details == null
        ? null
        : Map<String, dynamic>.from(_details!['ticket'] as Map);
    final messages = _details?['messages'] as List? ?? const [];
    final attachments = _details?['attachments'] as List? ?? const [];
    return Scaffold(
      appBar: AppBar(title: Text(ticket?['subject'] as String? ?? 'Ticket')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ticket == null
          ? ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_error != null) Text(_error!),
                OutlinedButton(onPressed: _load, child: const Text('Retry')),
              ],
            )
          : Column(
              children: [
                if (_error != null)
                  MaterialBanner(
                    content: Text(_error!),
                    actions: [
                      TextButton(
                        onPressed: () => setState(() => _error = null),
                        child: const Text('Dismiss'),
                      ),
                    ],
                  ),
                _ticketHeader(ticket),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      for (final raw in messages)
                        _messageBubble(Map<String, dynamic>.from(raw as Map)),
                      if (attachments.isNotEmpty) ...[
                        const Divider(),
                        const Text('Attachments'),
                        for (final raw in attachments)
                          _attachmentTile(
                            Map<String, dynamic>.from(raw as Map),
                          ),
                      ],
                    ],
                  ),
                ),
                _replyComposer(),
              ],
            ),
    );
  }

  Widget _ticketHeader(Map<String, dynamic> ticket) {
    final status = ticket['status'] as String? ?? 'open';
    final priority = ticket['priority'] as String? ?? 'normal';
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                Chip(label: Text(status.replaceAll('_', ' '))),
                Chip(label: Text(priority)),
                Chip(label: Text(ticket['category'] as String? ?? 'other')),
              ],
            ),
            Text(
              'First response target: ${ticket['firstResponseDueAt'] ?? 'not available'}'
              '${ticket['firstResponseOverdue'] == true ? ' · overdue' : ''}',
              style: const TextStyle(fontSize: 12),
            ),
            Text(
              'Resolution target: ${ticket['resolutionDueAt'] ?? 'not available'}'
              '${ticket['resolutionOverdue'] == true ? ' · overdue' : ''}',
              style: const TextStyle(fontSize: 12),
            ),
            const Text(
              'Configured internal targets only; not a guaranteed response or resolution commitment.',
              style: TextStyle(fontSize: 11),
            ),
            if (widget.agentMode) ...[
              const Divider(),
              Wrap(
                spacing: 8,
                children: [
                  DropdownButton<String>(
                    value: status,
                    items:
                        const [
                              'open',
                              'in_progress',
                              'waiting_customer',
                              'resolved',
                              'closed',
                            ]
                            .map(
                              (value) => DropdownMenuItem(
                                value: value,
                                child: Text(value.replaceAll('_', ' ')),
                              ),
                            )
                            .toList(),
                    onChanged: (value) {
                      if (value != null) _updateTicket({'status': value});
                    },
                  ),
                  DropdownButton<String>(
                    value: priority,
                    items: const ['low', 'normal', 'high', 'urgent']
                        .map(
                          (value) => DropdownMenuItem(
                            value: value,
                            child: Text(value),
                          ),
                        )
                        .toList(),
                    onChanged: (value) {
                      if (value != null) _updateTicket({'priority': value});
                    },
                  ),
                  if (ticket['assignedAgentId'] == null)
                    OutlinedButton(
                      onPressed: _claimTicket,
                      child: const Text('Assign to me'),
                    ),
                  if (widget.assignees.isNotEmpty)
                    DropdownButton<String>(
                      value:
                          widget.assignees.any(
                            (agent) =>
                                agent['userId'] == ticket['assignedAgentId'],
                          )
                          ? ticket['assignedAgentId'] as String?
                          : '',
                      hint: const Text('Reassign ticket'),
                      items: [
                        const DropdownMenuItem(
                          value: '',
                          child: Text('Unassigned'),
                        ),
                        for (final agent in widget.assignees)
                          DropdownMenuItem(
                            value: agent['userId'] as String,
                            child: Text(
                              agent['fullName'] as String? ??
                                  agent['userId'] as String,
                            ),
                          ),
                      ],
                      onChanged: (value) {
                        if (value != null) {
                          _updateTicket({'assignedAgentId': value});
                        }
                      },
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _messageBubble(Map<String, dynamic> message) {
    final internal = message['visibility'] == 'internal';
    return Card(
      color: internal ? Theme.of(context).colorScheme.tertiaryContainer : null,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(internal ? 'Internal note' : 'Message'),
            const SizedBox(height: 6),
            Text(message['body'] as String? ?? ''),
            const SizedBox(height: 6),
            Text(
              message['createdAt']?.toString() ?? '',
              style: Theme.of(context).textTheme.labelSmall,
            ),
          ],
        ),
      ),
    );
  }

  Widget _attachmentTile(Map<String, dynamic> attachment) => ListTile(
    leading: const Icon(Icons.attach_file),
    title: Text(attachment['fileName'] as String? ?? 'Attachment'),
    subtitle: Text(
      '${attachment['contentType']} · ${attachment['fileSize']} bytes',
    ),
    trailing: IconButton(
      tooltip: 'Download attachment',
      icon: const Icon(Icons.download),
      onPressed: () => _download(attachment),
    ),
  );

  Widget _replyComposer() => SafeArea(
    top: false,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.agentMode)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Internal note (hidden from customer)'),
              value: _internalNote,
              onChanged: (value) =>
                  setState(() => _internalNote = value ?? false),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              IconButton(
                tooltip: 'Attach file',
                onPressed: _busy ? null : _upload,
                icon: const Icon(Icons.attach_file),
              ),
              Expanded(
                child: TextField(
                  controller: _reply,
                  maxLines: 3,
                  minLines: 1,
                  maxLength: 10000,
                  decoration: const InputDecoration(
                    hintText: 'Write a reply',
                    border: OutlineInputBorder(),
                    counterText: '',
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Send reply',
                onPressed: _busy ? null : _sendReply,
                icon: _busy
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.send),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}
