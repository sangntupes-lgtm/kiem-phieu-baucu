import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_file_dialog/flutter_file_dialog.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import '../database/app_database.dart';
import '../utils/app_constants.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int _tab = 0;
  int? _electionId;
  Map<String, Object?>? _election;
  List<Map<String, Object?>> _candidates = [];
  List<Map<String, Object?>> _ballots = [];
  final _name = TextEditingController();
  final _org = TextEditingController();
  final _total = TextEditingController(text: '0');
  final _select = TextEditingController(text: '0');
  final _exclude = TextEditingController(text: '0');

  @override void initState() { super.initState(); _bootstrap(); }
  Future<void> _bootstrap() async {
    final list = await AppDatabase.instance.elections();
    final id = list.isEmpty ? await AppDatabase.instance.createElection() : list.first['id'] as int;
    await _load(id);
  }

  Future<void> _load(int id) async {
    final list = await AppDatabase.instance.elections();
    final e = list.firstWhere((x) => x['id'] == id);
    final cs = await AppDatabase.instance.candidates(id);
    final bs = await AppDatabase.instance.ballots(id);
    setState(() {
      _electionId = id; _election = e; _candidates = cs; _ballots = bs;
      _name.text = e['name']?.toString() ?? ''; _org.text = e['organization']?.toString() ?? '';
      _total.text = '${e['total_ballots'] ?? 0}'; _select.text = '${e['select_count'] ?? 0}'; _exclude.text = '${e['exclude_count'] ?? 0}';
    });
  }

  Future<void> _saveSetup({bool goEntry = false}) async {
    if (_electionId == null) return;

    FocusScope.of(context).unfocus();
    final name = _name.text.trim();
    final organization = _org.text.trim();
    final totalBallots = int.tryParse(_total.text.trim()) ?? 0;
    final selectCount = int.tryParse(_select.text.trim()) ?? 0;
    final excludeCount = int.tryParse(_exclude.text.trim()) ?? 0;

    if (totalBallots < 0 || selectCount < 0 || excludeCount < 0) {
      _error('Các số liệu thiết lập không được nhỏ hơn 0.');
      return;
    }
    if (_candidates.isNotEmpty && selectCount + excludeCount != _candidates.length) {
      _error('Số được chọn + số bị bỏ phải bằng số người trong danh sách.');
      return;
    }

    await AppDatabase.instance.updateElection(_electionId!, {
      'name': name,
      'organization': organization,
      'total_ballots': totalBallots,
      'select_count': selectCount,
      'exclude_count': excludeCount,
    });
    await _load(_electionId!);

    if (goEntry && mounted) {
      setState(() => _tab = 2);
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Đã lưu đầy đủ thông tin cuộc bầu cử')),
      );
    }
  }

  Future<void> _newElection() async {
    await _saveSetup();
    final id = await AppDatabase.instance.createElection();
    await _load(id); setState(() => _tab = 1);
  }

  Future<void> _chooseElection() async {
    await _saveSetup();
    if (!mounted) return;

    int? selectedId;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) {
          return FutureBuilder<List<Map<String, Object?>>>(
            future: AppDatabase.instance.elections(),
            builder: (context, snapshot) {
              final list = snapshot.data ?? const <Map<String, Object?>>[];
              return SafeArea(
                child: SizedBox(
                  height: MediaQuery.sizeOf(context).height * 0.72,
                  child: Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Cuộc bầu cử đã lưu',
                                style: Theme.of(context)
                                    .textTheme
                                    .titleLarge
                                    ?.copyWith(fontWeight: FontWeight.bold),
                              ),
                            ),
                            Text('${list.length} cuộc'),
                          ],
                        ),
                      ),
                      const Divider(height: 1),
                      Expanded(
                        child: snapshot.connectionState ==
                                ConnectionState.waiting
                            ? const Center(child: CircularProgressIndicator())
                            : ListView.builder(
                                itemCount: list.length,
                                itemBuilder: (_, i) {
                                  final e = list[i];
                                  final id = e['id'] as int;
                                  final name =
                                      (e['name']?.toString().trim().isNotEmpty ??
                                              false)
                                          ? e['name'].toString()
                                          : 'Cuộc bầu cử chưa đặt tên';
                                  return ListTile(
                                    leading: Icon(
                                      id == _electionId
                                          ? Icons.how_to_vote
                                          : Icons.folder_outlined,
                                    ),
                                    title: Text(
                                      name,
                                      style: TextStyle(
                                        fontWeight: id == _electionId
                                            ? FontWeight.bold
                                            : FontWeight.normal,
                                      ),
                                    ),
                                    subtitle: Text(
                                      '${e['organization'] ?? ''}\n'
                                      'Cập nhật: ${_fmt(e['updated_at'])}',
                                    ),
                                    isThreeLine: true,
                                    onTap: () {
                                      selectedId = id;
                                      Navigator.pop(sheetContext);
                                    },
                                    trailing: IconButton(
                                      tooltip: 'Xóa cuộc bầu cử',
                                      icon: const Icon(
                                        Icons.delete_outline,
                                        color: Colors.red,
                                      ),
                                      onPressed: () async {
                                        final confirmed =
                                            await showDialog<bool>(
                                          context: sheetContext,
                                          builder: (dialogContext) =>
                                              AlertDialog(
                                            title: const Text(
                                              'Xóa cuộc bầu cử?',
                                            ),
                                            content: Text(
                                              'Toàn bộ thông tin, ứng cử viên, '
                                              'phiếu đã nhập và lịch sử sửa của '
                                              '“$name” sẽ bị xóa vĩnh viễn.',
                                            ),
                                            actions: [
                                              TextButton(
                                                onPressed: () => Navigator.pop(
                                                  dialogContext,
                                                  false,
                                                ),
                                                child: const Text('Hủy'),
                                              ),
                                              FilledButton.icon(
                                                style: FilledButton.styleFrom(
                                                  backgroundColor: Colors.red,
                                                ),
                                                onPressed: () => Navigator.pop(
                                                  dialogContext,
                                                  true,
                                                ),
                                                icon: const Icon(Icons.delete),
                                                label: const Text('Xóa'),
                                              ),
                                            ],
                                          ),
                                        );

                                        if (confirmed != true) return;
                                        await AppDatabase.instance
                                            .deleteElection(id);

                                        if (id == _electionId) {
                                          final remaining = await AppDatabase
                                              .instance
                                              .elections();
                                          final nextId = remaining.isEmpty
                                              ? await AppDatabase.instance
                                                  .createElection()
                                              : remaining.first['id'] as int;
                                          if (mounted) {
                                            await _load(nextId);
                                          }
                                        }

                                        setSheetState(() {});
                                      },
                                    ),
                                  );
                                },
                              ),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );

    if (selectedId != null && selectedId != _electionId) {
      await _load(selectedId!);
    }
  }

  Future<void> _exportFile() async {
    if (_electionId == null) return;
    await _saveSetup();
    final data = await AppDatabase.instance.exportElection(_electionId!);
    final dir = await getTemporaryDirectory();
    final safe = (_name.text.trim().isEmpty ? 'cuoc_bau_cu' : _name.text.trim()).replaceAll(RegExp(r'[^a-zA-Z0-9_-]+'), '_');
    final file = File(p.join(dir.path, '${safe}_${DateTime.now().millisecondsSinceEpoch}.nsbau'));
    await file.writeAsString(const JsonEncoder.withIndent('  ').convert(data), flush: true);
    await SharePlus.instance.share(ShareParams(text: 'Tệp cuộc bầu cử từ phần mềm NGUYEN SANG', files: [XFile(file.path)]));
  }

  Future<void> _importFile() async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Nhập tệp .nsbau'),
        content: const Text('Bản V2 hiện ưu tiên hoạt động độc lập và xuất sao lưu. Chức năng nhập tệp sẽ được bổ sung ở bản tiếp theo.'),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Đóng'))],
      ),
    );
  }

  static String _fmt(Object? iso) { try { return DateFormat('dd/MM/yyyy HH:mm').format(DateTime.parse('$iso')); } catch (_) { return '$iso'; } }
  void _error(String text) => showDialog<void>(context: context, builder: (_) => AlertDialog(title: const Text('Thông báo'), content: Text(text), actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Đóng'))]));

  @override Widget build(BuildContext context) {
    final title = (_election?['name']?.toString().trim().isNotEmpty ?? false) ? _election!['name'].toString() : 'Cuộc bầu cử chưa đặt tên';
    return Scaffold(
      appBar: AppBar(title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text('KIỂM ĐẾM PHIẾU BẦU MOBILE PRO V3.6', style: TextStyle(fontWeight: FontWeight.bold)), Text(title, style: Theme.of(context).textTheme.bodySmall)]), actions: [PopupMenuButton<String>(tooltip: 'Quản lý cuộc bầu cử', onSelected: (v) { if (v == 'new') _newElection(); if (v == 'open') _importFile(); if (v == 'save') _exportFile(); if (v == 'saved') _chooseElection(); if (v == 'about') _about(); }, itemBuilder: (_) => const [
        PopupMenuItem(value: 'new', child: ListTile(leading: Icon(Icons.add_box), title: Text('Tạo cuộc bầu cử mới'))),
        PopupMenuItem(value: 'open', child: ListTile(leading: Icon(Icons.folder_open), title: Text('Mở tệp cuộc bầu cử'))),
        PopupMenuItem(value: 'save', child: ListTile(leading: Icon(Icons.save_alt), title: Text('Lưu cuộc bầu cử ra máy'))),
        PopupMenuItem(value: 'saved', child: ListTile(leading: Icon(Icons.history), title: Text('Cuộc bầu cử đã lưu'))),
        PopupMenuDivider(), PopupMenuItem(value: 'about', child: ListTile(leading: Icon(Icons.info_outline), title: Text('Thông tin phần mềm'))),
      ])]),
      body: _body(),
      bottomNavigationBar: NavigationBar(selectedIndex: _tab, onDestinationSelected: (v) => setState(() => _tab = v), destinations: const [
        NavigationDestination(icon: Icon(Icons.folder_copy_outlined), selectedIcon: Icon(Icons.folder_copy), label: 'Quản lý'),
        NavigationDestination(icon: Icon(Icons.settings_outlined), selectedIcon: Icon(Icons.settings), label: 'Thiết lập'),
        NavigationDestination(icon: Icon(Icons.how_to_vote_outlined), selectedIcon: Icon(Icons.how_to_vote), label: 'Nhập phiếu'),
        NavigationDestination(icon: Icon(Icons.list_alt_outlined), selectedIcon: Icon(Icons.list_alt), label: 'Danh sách'),
        NavigationDestination(icon: Icon(Icons.bar_chart_outlined), selectedIcon: Icon(Icons.bar_chart), label: 'Thống kê'),
      ]),
    );
  }

  Widget _body() {
    if (_electionId == null) return const Center(child: CircularProgressIndicator());
    return switch (_tab) { 0 => _management(), 1 => _setup(), 2 => _entry(), 3 => _ballotList(), _ => _stats() };
  }

  Widget _management() => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Quản lý cuộc bầu cử', style: Theme.of(context).textTheme.headlineSmall),
                  const SizedBox(height: 8),
                  Text('Đang mở: ${_election?['name']?.toString().trim().isNotEmpty == true ? _election!['name'] : 'Chưa đặt tên'}'),
                  Text('Số ứng cử viên: ${_candidates.length} • Số phiếu đã nhập: ${_ballots.length}/${_election?['total_ballots'] ?? 0}'),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          _bigButton(Icons.add_box, 'Tạo cuộc bầu cử mới', 'Tự lưu cuộc đang làm rồi tạo cuộc mới', _newElection),
          _bigButton(Icons.history, 'Cuộc bầu cử đã lưu', 'Mở lại và tiếp tục chỉnh sửa thông tin, số phiếu và phiếu bầu', _chooseElection),
          _bigButton(Icons.folder_open, 'Mở tệp .nsbau', 'Nhập dữ liệu sẽ được bổ sung ở bản tiếp theo', _importFile),
          _bigButton(Icons.save_alt, 'Lưu/Chia sẻ cuộc bầu cử', 'Xuất đầy đủ dữ liệu và lịch sử sửa phiếu', _exportFile),
        ],
      );

  Widget _bigButton(IconData icon, String title, String sub, VoidCallback tap) => Card(child: ListTile(leading: Icon(icon, size: 34), title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)), subtitle: Text(sub), trailing: const Icon(Icons.chevron_right), onTap: tap));

  Widget _setup() => ListView(padding: const EdgeInsets.all(12), children: [
    Text('2. THIẾT LẬP', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)), const SizedBox(height: 10),
    TextField(controller: _name, decoration: const InputDecoration(labelText: 'Tên cuộc bầu cử (có thể để trống)')), const SizedBox(height: 10),
    TextField(controller: _org, decoration: const InputDecoration(labelText: 'Cấp / đơn vị tổ chức')), const SizedBox(height: 10),
    Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('THÔNG TIN NGÀY GIỜ', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            Text('Ngày giờ tạo: ${_fmt(_election?['created_at'])}'),
            Text('Cập nhật gần nhất: ${_fmt(_election?['updated_at'])}'),
          ],
        ),
      ),
    ),
    const SizedBox(height: 10),
    Row(children: [Expanded(child: TextField(controller: _total, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Tổng số phiếu'))), const SizedBox(width: 8), Expanded(child: TextField(controller: _select, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Số được chọn'))), const SizedBox(width: 8), Expanded(child: TextField(controller: _exclude, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Số bị bỏ')))]),
    const SizedBox(height: 12), Row(children: [Expanded(child: Text('DANH SÁCH NGƯỜI ĐƯỢC BẦU', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold))), FilledButton.icon(onPressed: _saveSetup, icon: const Icon(Icons.save), label: const Text('LƯU THÔNG TIN'))]),
    const SizedBox(height: 6),
    Row(children: [
      Expanded(child: FilledButton.tonalIcon(onPressed: _candidateDialog, icon: const Icon(Icons.person_add), label: const Text('Thêm người ứng cử'))),
      const SizedBox(width: 8),
      Expanded(child: OutlinedButton.icon(onPressed: () => _saveSetup(goEntry: true), icon: const Icon(Icons.arrow_forward), label: const Text('Sang nhập phiếu'))),
    ]),
    ..._candidates.map((c) => Card(child: ListTile(leading: CircleAvatar(child: Text('${c['seq']}')), title: Text('${c['name']}'), subtitle: Text('${c['note'] ?? ''}'), onTap: () => _candidateDialog(c), trailing: IconButton(icon: const Icon(Icons.delete_outline), onPressed: () async { await AppDatabase.instance.deleteCandidate(c['id'] as int); await _load(_electionId!); })))).toList(),
  ]);

  Future<void> _candidateDialog([Map<String, Object?>? c]) async {
    final n = TextEditingController(text: c?['name']?.toString() ?? ''); final note = TextEditingController(text: c?['note']?.toString() ?? '');
    await showDialog<String>(context: context, builder: (ctx) => AlertDialog(title: Text(c == null ? 'Thêm người ứng cử' : 'Chỉnh sửa người ứng cử'), content: Column(mainAxisSize: MainAxisSize.min, children: [TextField(controller: n, autofocus: true, textInputAction: TextInputAction.next, decoration: const InputDecoration(labelText: 'Họ và tên')), const SizedBox(height: 10), TextField(controller: note, decoration: const InputDecoration(labelText: 'Ghi chú'), onSubmitted: (_) => Navigator.pop(ctx, 'save'))]), actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Hủy')), FilledButton(onPressed: () => Navigator.pop(ctx, 'save'), child: const Text('Lưu'))])).then((v) async {
      if (v == 'save' && n.text.trim().isNotEmpty) { if (c == null) { await AppDatabase.instance.addCandidate(_electionId!, n.text, note.text); } else { await AppDatabase.instance.updateCandidate(c['id'] as int, n.text, note.text); } await _load(_electionId!); }
    });
  }

  Future<void> _onBallotSaved(Map<String, Object?> ballot) async {
    if (!mounted) return;
    setState(() {
      _ballots = [..._ballots, ballot];
    });
  }

  Widget _entry() => BallotEntry(
        election: _election!,
        candidates: _candidates,
        ballotCount: _ballots.length,
        onSaved: _onBallotSaved,
      );

  Widget _ballotList() => ListView(padding: const EdgeInsets.all(12), children: [
    Text('4. DANH SÁCH PHIẾU', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)), const SizedBox(height: 8),
    if (_ballots.isEmpty) const Card(child: Padding(padding: EdgeInsets.all(24), child: Center(child: Text('Chưa có phiếu nào')))),
    ..._ballots.reversed.map((b) { final excluded = (jsonDecode('${b['excluded_json']}') as List).join(', '); final edited = b['edited'] == 1; return Card(child: ListTile(leading: CircleAvatar(child: Text('${b['ballot_no']}')), title: Text(b['is_valid'] == 1 ? 'HỢP LỆ' : 'KHÔNG HỢP LỆ – ${b['invalid_reason']}', style: TextStyle(fontWeight: FontWeight.bold, color: b['is_valid'] == 1 ? Colors.green.shade800 : Colors.red.shade800)), subtitle: Text('Số bị bỏ: ${excluded.isEmpty ? 'Không có / phiếu trắng' : excluded}\n${edited ? 'ĐÃ SỬA' : 'CHƯA SỬA'} • ${_fmt(b['updated_at'])}'), isThreeLine: true, onTap: () => _ballotDetails(b), trailing: const Icon(Icons.chevron_right))); }).toList(),
  ]);

  Future<void> _ballotDetails(Map<String, Object?> b) async {
    final histories = await AppDatabase.instance.edits(b['id'] as int);
    if (!mounted) return;
    await showModalBottomSheet<void>(context: context, isScrollControlled: true, showDragHandle: true, builder: (ctx) => DraggableScrollableSheet(expand: false, initialChildSize: .78, maxChildSize: .95, builder: (_, scroll) => ListView(controller: scroll, padding: const EdgeInsets.all(16), children: [
      Text('Chi tiết phiếu số ${b['ballot_no']}', style: Theme.of(context).textTheme.headlineSmall), const SizedBox(height: 8), Text('Trạng thái: ${b['edited'] == 1 ? 'ĐÃ SỬA' : 'CHƯA SỬA'}', style: const TextStyle(fontWeight: FontWeight.bold)), Text('Cập nhật: ${_fmt(b['updated_at'])}'), const Divider(),
      FilledButton.icon(onPressed: () async { Navigator.pop(ctx); await _editBallotDialog(b); }, icon: const Icon(Icons.edit), label: const Text('Chỉnh sửa phiếu')),
      const SizedBox(height: 12), Text('Lịch sử sửa chữa', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
      if (histories.isEmpty) const Padding(padding: EdgeInsets.symmetric(vertical: 18), child: Text('Phiếu này chưa từng được sửa.')),
      ...histories.map((h) { final before = jsonDecode('${h['before_json']}') as Map; final after = jsonDecode('${h['after_json']}') as Map; return Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(_fmt(h['edited_at']), style: const TextStyle(fontWeight: FontWeight.bold)), const SizedBox(height: 6), Text('Trước: bị bỏ ${before['excluded_json']} • ${before['is_valid'] == 1 ? 'Hợp lệ' : 'Không hợp lệ: ${before['invalid_reason']}'}'), Text('Sau: bị bỏ ${after['excluded_json']} • ${after['is_valid'] == 1 ? 'Hợp lệ' : 'Không hợp lệ: ${after['invalid_reason']}'}')]))); }).toList(),
    ])));
  }

  Future<void> _editBallotDialog(Map<String, Object?> b) async {
    final initial = (jsonDecode('${b['excluded_json']}') as List).map((x) => x as int).toSet();
    final selected = <int>{...initial};
    final ok = await showDialog<bool>(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, setLocal) => AlertDialog(title: Text('Sửa phiếu số ${b['ballot_no']}'), content: SizedBox(width: double.maxFinite, child: ListView(shrinkWrap: true, children: _candidates.map((c) { final seq = c['seq'] as int; return CheckboxListTile(value: selected.contains(seq), title: Text('$seq. ${c['name']}'), subtitle: const Text('Tích = người bị bỏ'), onChanged: (v) => setLocal(() { if (v == true) selected.add(seq); else selected.remove(seq); })); }).toList())), actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Hủy')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Lưu sửa chữa'))])));
    if (ok == true) { final result = _validateExcluded(selected.toList()); await AppDatabase.instance.editBallot(b, selected.toList()..sort(), result.$1, result.$2); await _load(_electionId!); }
  }

  (bool, String) _validateExcluded(List<int> excluded) {
    if (excluded.length == _candidates.length || (_candidates.isNotEmpty && excluded.isEmpty && (_election?['select_count'] as int? ?? 0) == 0)) return (false, 'PHIẾU TRẮNG');
    final required = _election?['exclude_count'] as int? ?? 0;
    return excluded.length == required ? (true, '') : (false, 'BỎ SAI SỐ LƯỢNG');
  }

  Widget _stats() {
    final valid = _ballots.where((b) => b['is_valid'] == 1).toList(); final invalid = _ballots.length - valid.length; final blank = _ballots.where((b) => '${b['invalid_reason']}' == 'PHIẾU TRẮNG').length;
    final counts = <int, int>{for (final c in _candidates) c['seq'] as int: 0};
    for (final b in valid) { final excluded = (jsonDecode('${b['excluded_json']}') as List).cast<int>().toSet(); for (final seq in counts.keys) { if (!excluded.contains(seq)) counts[seq] = counts[seq]! + 1; } }
    final ranking = _candidates.map((c) => (c: c, votes: counts[c['seq']] ?? 0)).toList()..sort((a,b) => b.votes.compareTo(a.votes));
    return ListView(padding: const EdgeInsets.all(12), children: [
      Row(children: [Expanded(child: _metric('Đã nhập', '${_ballots.length}/${_election?['total_ballots'] ?? 0}', Icons.ballot)), Expanded(child: _metric('Hợp lệ', '$valid'.split('[').first == '[]' ? '0' : '${valid.length}', Icons.check_circle)), Expanded(child: _metric('Không hợp lệ', '$invalid', Icons.cancel))]),
      Row(children: [Expanded(child: _metric('Phiếu trắng', '$blank', Icons.description_outlined)), Expanded(child: _metric('Ứng cử viên', '${_candidates.length}', Icons.groups)), Expanded(child: _metric('Đã sửa', '${_ballots.where((b) => b['edited'] == 1).length}', Icons.edit_note))]),
      const SizedBox(height: 8), FilledButton.icon(onPressed: () => _exportPdf(ranking, valid.length, invalid, blank), icon: const Icon(Icons.picture_as_pdf), label: const Text('XUẤT PDF')),
      const SizedBox(height: 10), Text('XẾP HẠNG KẾT QUẢ', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
      ...ranking.asMap().entries.map((entry) { final r = entry.value; final pct = valid.isEmpty ? 0.0 : r.votes * 100 / valid.length; return Card(child: ListTile(leading: CircleAvatar(child: Text('${entry.key + 1}')), title: Text('${r.c['name']}', style: const TextStyle(fontWeight: FontWeight.bold)), subtitle: LinearProgressIndicator(value: pct / 100), trailing: Text('${r.votes}\n${pct.toStringAsFixed(1)}%', textAlign: TextAlign.right))); }).toList(),
    ]);
  }

  Widget _metric(String title, String value, IconData icon) => Card(child: Padding(padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6), child: Column(children: [Icon(icon), const SizedBox(height: 4), Text(value, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)), Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 11))])));

  Future<pw.Font> _loadPdfFont({required bool bold}) async {
    final candidates = bold
        ? <String>[
            '/system/fonts/NotoSans-Bold.ttf',
            '/system/fonts/Roboto-Bold.ttf',
          ]
        : <String>[
            '/system/fonts/NotoSans-Regular.ttf',
            '/system/fonts/Roboto-Regular.ttf',
          ];

    for (final path in candidates) {
      final file = File(path);
      if (await file.exists()) {
        final bytes = await file.readAsBytes();
        return pw.Font.ttf(ByteData.sublistView(bytes));
      }
    }

    throw StateError('Không tìm thấy phông chữ Unicode trên thiết bị.');
  }

  String _safeFileName(String value) {
    final cleaned = value
        .trim()
        .replaceAll(RegExp(r'[\\/:*?"<>|]+'), '_')
        .replaceAll(RegExp(r'\s+'), '_');
    return cleaned.isEmpty ? 'bao_cao_kiem_dem_phieu_bau' : cleaned;
  }

  Future<void> _exportPdf(
    List<({Map<String, Object?> c, int votes})> ranking,
    int valid,
    int invalid,
    int blank,
  ) async {
    if (_electionId == null) return;

    try {
      await _saveSetup();
      final currentElection =
          await AppDatabase.instance.electionById(_electionId!);
      if (currentElection == null) {
        throw StateError('Không tìm thấy thông tin cuộc bầu cử.');
      }

      final regularFont = await _loadPdfFont(bold: false);
      pw.Font boldFont;
      try {
        boldFont = await _loadPdfFont(bold: true);
      } catch (_) {
        boldFont = regularFont;
      }

      final now = DateTime.now();
      final electionName =
          (currentElection['name']?.toString().trim().isNotEmpty ?? false)
              ? currentElection['name'].toString().trim()
              : 'CUỘC BẦU CỬ CHƯA ĐẶT TÊN';
      final organization =
          (currentElection['organization']?.toString().trim().isNotEmpty ??
                  false)
              ? currentElection['organization'].toString().trim()
              : 'Chưa nhập';
      final createdAt = _fmt(currentElection['created_at']);
      final updatedAt = _fmt(currentElection['updated_at']);
      final exportedAt = DateFormat('dd/MM/yyyy HH:mm:ss').format(now);

      pw.TextStyle normal([double size = 10]) =>
          pw.TextStyle(font: regularFont, fontSize: size);
      pw.TextStyle bold([double size = 10]) =>
          pw.TextStyle(font: boldFont, fontSize: size);

      final document = pw.Document(
        title: 'Báo cáo kiểm đếm phiếu bầu - $electionName',
        author: AppConstants.developer,
        creator: AppConstants.fullName,
      );

      document.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(28),
          footer: (pageContext) => pw.Align(
            alignment: pw.Alignment.centerRight,
            child: pw.Text(
              'Trang ${pageContext.pageNumber} • Xuất lúc $exportedAt',
              style: normal(8),
            ),
          ),
          build: (pageContext) {
            final rows = ranking.asMap().entries.map((entry) {
              final item = entry.value;
              final selectedVotes = item.votes;
              final notSelectedVotes =
                  valid > selectedVotes ? valid - selectedVotes : 0;
              final selectedPct =
                  valid == 0 ? 0.0 : selectedVotes * 100 / valid;
              final notSelectedPct =
                  valid == 0 ? 0.0 : notSelectedVotes * 100 / valid;

              return <String>[
                '${entry.key + 1}',
                item.c['name']?.toString() ?? '',
                '$selectedVotes',
                '${selectedPct.toStringAsFixed(1)}%',
                '$notSelectedVotes',
                '${notSelectedPct.toStringAsFixed(1)}%',
              ];
            }).toList();

            return <pw.Widget>[
              pw.Center(
                child: pw.Text(
                  'BÁO CÁO KIỂM ĐẾM PHIẾU BẦU',
                  style: bold(20),
                  textAlign: pw.TextAlign.center,
                ),
              ),
              pw.SizedBox(height: 8),
              pw.Center(
                child: pw.Text(
                  electionName,
                  style: bold(15),
                  textAlign: pw.TextAlign.center,
                ),
              ),
              pw.SizedBox(height: 14),
              pw.Container(
                width: double.infinity,
                padding: const pw.EdgeInsets.all(10),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(width: 0.7),
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text('Đơn vị tổ chức: $organization', style: normal()),
                    pw.Text(
                      'Ngày giờ tạo cuộc bầu cử: $createdAt',
                      style: normal(),
                    ),
                    pw.Text(
                      'Cập nhật gần nhất: $updatedAt',
                      style: normal(),
                    ),
                    pw.Text(
                      'Ngày giờ xuất báo cáo: $exportedAt',
                      style: normal(),
                    ),
                  ],
                ),
              ),
              pw.SizedBox(height: 14),
              pw.Text('THỐNG KÊ PHIẾU', style: bold(13)),
              pw.SizedBox(height: 6),
              pw.TableHelper.fromTextArray(
                headers: const ['Nội dung', 'Số lượng'],
                data: [
                  [
                    'Tổng số phiếu theo thiết lập',
                    '${currentElection['total_ballots'] ?? 0}',
                  ],
                  ['Số phiếu đã nhập', '${_ballots.length}'],
                  ['Phiếu hợp lệ', '$valid'],
                  ['Phiếu không hợp lệ', '$invalid'],
                  ['Phiếu trắng', '$blank'],
                  ['Số ứng cử viên', '${_candidates.length}'],
                ],
                headerStyle: bold(10),
                cellStyle: normal(10),
                headerDecoration:
                    const pw.BoxDecoration(color: PdfColors.grey300),
                columnWidths: const {
                  0: pw.FlexColumnWidth(3),
                  1: pw.FlexColumnWidth(1),
                },
              ),
              pw.SizedBox(height: 16),
              pw.Text('XẾP HẠNG KẾT QUẢ', style: bold(13)),
              pw.SizedBox(height: 6),
              pw.TableHelper.fromTextArray(
                headers: const [
                  'Hạng',
                  'Họ và tên',
                  'Được chọn',
                  'Tỷ lệ chọn',
                  'Không chọn',
                  'Tỷ lệ không chọn',
                ],
                data: rows,
                headerStyle: bold(8.5),
                cellStyle: normal(8.5),
                headerDecoration:
                    const pw.BoxDecoration(color: PdfColors.grey300),
                cellAlignment: pw.Alignment.center,
                cellAlignments: const {
                  1: pw.Alignment.centerLeft,
                },
                columnWidths: const {
                  0: pw.FlexColumnWidth(0.55),
                  1: pw.FlexColumnWidth(2.6),
                  2: pw.FlexColumnWidth(0.9),
                  3: pw.FlexColumnWidth(1.0),
                  4: pw.FlexColumnWidth(0.9),
                  5: pw.FlexColumnWidth(1.15),
                },
              ),
              pw.SizedBox(height: 26),
              pw.Align(
                alignment: pw.Alignment.centerRight,
                child: pw.Column(
                  children: [
                    pw.Text('NGƯỜI LẬP BÁO CÁO', style: bold()),
                    pw.SizedBox(height: 42),
                    pw.Text('(Ký và ghi rõ họ tên)', style: normal()),
                  ],
                ),
              ),
            ];
          },
        ),
      );

      final bytes = await document.save();
      final fileName =
          '${_safeFileName(electionName)}_'
          '${DateFormat('yyyyMMdd_HHmmss').format(now)}.pdf';

      final tempDir = await getTemporaryDirectory();
      final tempFile = File(p.join(tempDir.path, fileName));
      await tempFile.writeAsBytes(bytes, flush: true);

      if (!mounted) return;

      final action = await showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        builder: (sheetContext) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Bạn muốn làm gì với file PDF?',
                  style: Theme.of(sheetContext)
                      .textTheme
                      .titleLarge
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 14),
                ListTile(
                  leading: const Icon(Icons.save_alt),
                  title: const Text('Lưu vào máy'),
                  subtitle: const Text(
                    'Chọn thư mục Download, Documents hoặc thư mục khác',
                  ),
                  onTap: () => Navigator.pop(sheetContext, 'save'),
                ),
                ListTile(
                  leading: const Icon(Icons.share_outlined),
                  title: const Text('Chia sẻ'),
                  subtitle: const Text(
                    'Gửi qua Zalo, Gmail, Messenger hoặc ứng dụng khác',
                  ),
                  onTap: () => Navigator.pop(sheetContext, 'share'),
                ),
                ListTile(
                  leading: const Icon(Icons.close),
                  title: const Text('Hủy'),
                  onTap: () => Navigator.pop(sheetContext, 'cancel'),
                ),
              ],
            ),
          ),
        ),
      );

      if (action == null || action == 'cancel') {
        return;
      }

      if (action == 'save') {
        final savedPath = await FlutterFileDialog.saveFile(
          params: SaveFileDialogParams(
            sourceFilePath: tempFile.path,
            fileName: fileName,
            localOnly: true,
          ),
        );

        if (!mounted) return;

        if (savedPath == null || savedPath.trim().isEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Bạn đã hủy lưu tệp PDF.'),
            ),
          );
          return;
        }

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Đã lưu PDF vào điện thoại:\n$savedPath'),
          ),
        );
        return;
      }

      if (action == 'share') {
        final box = context.findRenderObject() as RenderBox?;
        final shareOrigin = box == null
            ? null
            : box.localToGlobal(Offset.zero) & box.size;

        await SharePlus.instance.share(
          ShareParams(
            title: 'Báo cáo kiểm đếm phiếu bầu',
            subject: electionName,
            text: 'Báo cáo kiểm đếm phiếu bầu: $electionName',
            files: [
              XFile(
                tempFile.path,
                mimeType: 'application/pdf',
              ),
            ],
            sharePositionOrigin: shareOrigin,
          ),
        );

        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Đã mở bảng chia sẻ PDF.'),
          ),
        );
      }
    } catch (error, stackTrace) {
      debugPrint('PDF export error: $error');
      debugPrintStack(stackTrace: stackTrace);
      if (mounted) {
        _error(
          'Không thể xuất PDF.\n'
          'Chi tiết: $error',
        );
      }
    }
  }

  void _about() => showAboutDialog(context: context, applicationName: AppConstants.fullName, applicationVersion: AppConstants.version, children: const [Text('Phát triển bởi: NGUYEN SANG'), Text('ZALO: 0976688173')]);
}

class BallotEntry extends StatefulWidget {
  const BallotEntry({super.key, required this.election, required this.candidates, required this.ballotCount, required this.onSaved});
  final Map<String, Object?> election; final List<Map<String, Object?>> candidates; final int ballotCount; final Future<void> Function(Map<String, Object?> ballot) onSaved;
  @override State<BallotEntry> createState() => _BallotEntryState();
}

class _BallotEntryState extends State<BallotEntry> {
  bool numberMode = true; final input = TextEditingController(); final excluded = <int>{};
  (bool, String, List<int>) parse() {
    List<int> values;
    if (numberMode) { values = input.text.trim().isEmpty ? <int>[] : input.text.split(RegExp(r'[,;\s]+')).where((x) => x.isNotEmpty).map((x) => int.tryParse(x)).whereType<int>().toSet().toList(); } else { values = excluded.toList(); }
    values.sort();
    final max = widget.candidates.length;
    if (values.any((x) => x < 1 || x > max)) return (false, 'CÓ SỐ NGOÀI DANH SÁCH', values);
    if (values.length == max || (values.isEmpty && (widget.election['select_count'] as int? ?? 0) == 0)) return (false, 'PHIẾU TRẮNG', values);
    final required = widget.election['exclude_count'] as int? ?? 0;
    if (values.length != required) return (false, 'BỎ SAI SỐ LƯỢNG', values);
    return (true, '', values);
  }
  Future<void> save({bool blank = false}) async {
    final total = widget.election['total_ballots'] as int? ?? 0;
    if (total > 0 && widget.ballotCount >= total) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Đã nhập đủ tổng số phiếu. Hãy sửa tổng số phiếu trong Thiết lập.'))); return; }
    final result = blank ? (false, 'PHIẾU TRẮNG', List<int>.generate(widget.candidates.length, (i) => i + 1)) : parse();
    final ballotId = await AppDatabase.instance.addBallot(
      widget.election['id'] as int,
      result.$3,
      result.$1,
      result.$2,
    );
    final savedBallot = await AppDatabase.instance.ballotById(ballotId);

    input.clear();
    excluded.clear();
    if (mounted) {
      setState(() {});
    }

    if (savedBallot != null) {
      await widget.onSaved(savedBallot);
    }

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          duration: const Duration(milliseconds: 700),
          content: Text(
            result.$1
                ? 'Đã ghi phiếu hợp lệ'
                : 'Đã ghi phiếu không hợp lệ: ${result.$2}',
          ),
        ),
      );
    }
  }
  @override Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(12), children: [
    Row(children: [Expanded(child: Text('3. NHẬP PHIẾU', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold))), SegmentedButton<bool>(segments: const [ButtonSegment(value: true, label: Text('Nhập số')), ButtonSegment(value: false, label: Text('Tích chọn'))], selected: {numberMode}, onSelectionChanged: (s) => setState(() => numberMode = s.first))]),
    const SizedBox(height: 10), Card(child: Padding(padding: const EdgeInsets.all(14), child: Text('Phiếu tiếp theo: ${widget.ballotCount + 1} • Số cần bỏ: ${widget.election['exclude_count']} • Tích/nhập số của người BỊ BỎ', style: const TextStyle(fontWeight: FontWeight.bold)))),
    if (numberMode) ...[TextField(controller: input, keyboardType: TextInputType.number, autofocus: true, decoration: const InputDecoration(labelText: 'Nhập các số bị bỏ', hintText: 'Ví dụ: 2, 5, 7'), onSubmitted: (_) => save()), const SizedBox(height: 6), const Text('Các số cách nhau bằng dấu phẩy, dấu chấm phẩy hoặc khoảng trắng. Nhấn Enter để lưu phiếu.')]
    else ...widget.candidates.map((c) { final seq = c['seq'] as int; return CheckboxListTile(value: excluded.contains(seq), title: Text('$seq. ${c['name']}'), subtitle: Text('${c['note'] ?? ''}'), onChanged: (v) => setState(() { if (v == true) excluded.add(seq); else excluded.remove(seq); })); }),
    const SizedBox(height: 12), Row(children: [Expanded(child: OutlinedButton.icon(onPressed: () => save(blank: true), icon: const Icon(Icons.description_outlined), label: const Text('GHI PHIẾU TRẮNG'))), const SizedBox(width: 10), Expanded(child: FilledButton.icon(onPressed: save, icon: const Icon(Icons.save), label: const Text('GHI PHIẾU')))]),
  ]);
}
