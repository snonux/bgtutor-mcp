import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

typedef Json = Map<String, dynamic>;

class Problem implements Exception {
  const Problem(this.message);
  final String message;
}

class Access {
  const Access(this.token, this.key);
  final String token, key;

  static Future<Access> vault() async {
    Future<String> read(String name) async {
      final result = await Process.run('foostore', [
        'read',
        '--backend',
        'keepass',
        '--exact',
        '--raw',
        '--non-interactive',
        '--field',
        'Password',
        '--',
        'Infra/$name',
      ]);
      final value = (result.stdout as String).trim();
      if (result.exitCode != 0 || value.isEmpty) {
        throw const Problem(
          'Could not read the two Infra entries from foostore.',
        );
      }
      return value;
    }

    return Access(
      await read('bgtutor-mcp'),
      await read('bgtutor-openai-api-key.txt'),
    );
  }
}

// The same activity object survives a voice change or a spoken scene switch.
class Everyday {
  Everyday(this.data);
  Json data;
  bool finished = false;
  int startLine = 0;
  Json get scene => data['scene'];
  Json get talk => data['talk'];
  Json get options => talk['options'];
  int get turns => data['resume']?['turns'] ?? 0;
  String get material => 'talk/${scene["id"]}';
  String get title => scene['title'];
  void switchScene(Json next, int offset) {
    data = next;
    startLine = offset;
    finished = false;
  }

  void twist(int number) {
    data = {
      ...data,
      'talk': {...talk, 'complication': number},
    };
  }
}

class Chapter {
  Chapter.activity(this.title, this.id, this.note, {this.everyday})
    : review = false,
      index = 0;
  factory Chapter.talk(Json data) {
    final activity = Everyday(data);
    return Chapter.activity(
      activity.title,
      activity.material,
      '',
      everyday: activity,
    );
  }
  final Everyday? everyday;
  bool get podcast => id.startsWith('podcast/');
  bool get activity => index == 0;
  bool get grammar => id.startsWith('study/grammar-rules/');
  Chapter(Json data)
    : everyday = null,
      id = data['material_id'],
      index = data['index'],
      title = data['title'],
      review = data['status'] == 'review',
      note = data['note'] ?? '';
  final String id, title, note;
  final int index;
  final bool review;
  String get number => id.split('/').last.split('-').first;
  String get label => everyday != null
      ? 'Everyday · ${everyday!.options['level']}'
      : podcast
      ? 'Podcast'
      : activity
      ? 'Practice'
      : id == 'study/interview'
      ? 'Interview'
      : grammar
      ? 'Grammar $number'
      : 'Study · $index';
}

class Tutor {
  Tutor(this.access, this.client) : endpoint = Uri.https(host, '/mcp');
  Tutor.localTest(this.client, int port)
    : access = const Access('', ''),
      endpoint = Uri.http('127.0.0.1:$port', '/mcp');
  final Uri endpoint;
  final tools = <String, Json>{};
  String instructions = '';
  String protocol = '';
  List<Json> tests = [];
  // Scope local state to this login without copying credentials into preferences.
  late final String scope = sha256
      .convert(utf8.encode('$endpoint\n${access.token}'))
      .toString();
  static const syncTool = 'sync_study_progress';
  static const talkSync = 'save_conversation_progress';
  bool get hasTalk => tools.containsKey('start_conversation');
  bool get hasLessons => tools.containsKey('get_citizenship_plan');
  bool modelTool(String name) =>
      name != syncTool && name != talkSync && tools.containsKey(name);
  bool offered(String name, Chapter? chapter) {
    if (!modelTool(name)) return false;
    if (name.contains('vocabulary') || name.contains('mistake')) return true;
    if (chapter?.everyday != null) {
      return const {
        'list_scenarios',
        'start_conversation',
        'introduce_complication',
        'finish_conversation',
        'get_conversation_stats',
        'get_conversation_context',
      }.contains(name);
    }
    if (chapter?.podcast == true) {
      return const {
        'list_episodes',
        'get_paragraph',
        'read_episode',
      }.contains(name);
    }
    return name.contains('citizenship');
  }

  Iterable<Json> toolsFor(Chapter? chapter) =>
      functions.where((f) => offered(f['name'], chapter));
  Json? resume;
  void acceptCheckpoint(Json? value) {
    if (value != null && value['updated_ms'] > (resume?['updated_ms'] ?? 0)) {
      resume = value;
    }
  }

  bool matches(Chapter chapter) =>
      resume?['material_id'] == chapter.id && resume?['index'] == chapter.index;
  Iterable<Json> get functions => tools.values
      .where((t) => modelTool(t['name']))
      .map(
        (t) => <String, dynamic>{
          'type': 'function',
          'name': t['name'],
          'description': t['description'],
          'parameters': t['inputSchema'],
        },
      );
  bool readOnly(String name) =>
      tools[name]?['annotations']?['readOnlyHint'] == true;

  final Access access;
  final http.Client client;
  // The standalone Dart checks also initialize MCP without a Flutter engine.
  // The handshake test compares this version with all three manifests.
  static const clientVersion = '0.3.0';
  static const host = 'bgtutor-mcp.f3s.buetow.org';
  int _id = 0;
  String version = '';

  // Keep the usage ledger out of tool schemas and lesson content.
  Future<Json> syncUsage(String device, Json days) async {
    final request = http.Request('POST', endpoint.replace(path: '/usage'))
      ..followRedirects = false
      ..headers.addAll({
        'Authorization': 'Bearer ${access.token}',
        'Content-Type': 'application/json',
      })
      ..body = jsonEncode({'device': device, 'days': days});
    final result = await client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(const Duration(seconds: 10));
    if (result.statusCode != 200) {
      throw const Problem('Usage sync unavailable.');
    }
    return jsonDecode(result.body)['others'] as Json;
  }

  Future<Json> _call(
    String method,
    Json params, {
    bool notification = false,
  }) async {
    final id = ++_id;
    final req = http.Request('POST', endpoint)
      ..followRedirects = false
      ..headers.addAll({
        if (access.token.isNotEmpty) 'Authorization': 'Bearer ${access.token}',
        'Content-Type': 'application/json',
        if (protocol.isNotEmpty) 'MCP-Protocol-Version': protocol,
        'Accept': 'application/json, text/event-stream',
      })
      ..bodyBytes = utf8.encode(
        jsonEncode({
          'jsonrpc': '2.0',
          if (!notification) 'id': id,
          'method': method,
          'params': params,
        }),
      );
    final res = await client
        .send(req)
        .then(http.Response.fromStream)
        .timeout(const Duration(seconds: 18));
    if (notification && res.statusCode == 202) return {};
    if (res.statusCode == 401) {
      throw const Problem('Check your f3s bearer token.');
    }
    if (res.statusCode != 200) {
      throw Problem('f3s returned HTTP ${res.statusCode}.');
    }
    return decode(utf8.decode(res.bodyBytes), id);
  }

  // This stateless server can return a single result as JSON or as an SSE event.
  static Json decode(String body, int id) {
    for (final line
        in body.trimLeft().startsWith('{')
            ? [body]
            : const LineSplitter()
                  .convert(body)
                  .where((l) => l.startsWith('data:'))
                  .map((l) => l.substring(5))) {
      final message = jsonDecode(line) as Json;
      if (message['id'] != id) continue;
      final result = message['result'];
      if (result is Json && result['isError'] != true) return result;
      break;
    }
    throw const Problem('The tutor could not complete that request.');
  }

  Future<Json> tool(String name, [Json arguments = const {}]) async {
    if (!tools.containsKey(name)) throw const Problem('Unknown MCP tool.');
    final result = await _call('tools/call', {
      'name': name,
      'arguments': arguments,
    });
    return result['structuredContent'] as Json;
  }

  Future<List<Chapter>> chapters() async {
    final hello = await _call('initialize', {
      'protocolVersion': '2025-03-26',
      'clientInfo': {'name': 'bg-tutor', 'version': clientVersion},
      'capabilities': {},
    });
    final info = hello['serverInfo'];
    if (info['name'] != 'bulgarian-citizenship-tutor' &&
        info['name'] != 'bulgarian-conversation-tutor') {
      throw const Problem('Expected the Bulgarian tutor.');
    }
    version = info['version'];
    instructions = hello['instructions'];
    protocol = hello['protocolVersion'];
    await _call('notifications/initialized', {}, notification: true);
    String? cursor;
    do {
      final result = await _call('tools/list', {"cursor": ?cursor});
      for (final entry in (result['tools'] as List).cast<Json>()) {
        tools[entry['name']] = entry;
      }
      cursor = result['nextCursor'];
    } while (cursor != null && cursor.isNotEmpty);
    if (!hasLessons && hasTalk) return [];
    final catalog = await tool('list_citizenship_materials');
    tests = (catalog['tests'] as List)
        .cast<Json>()
        .where((t) => t['ready'] == true)
        .toList();
    return plan();
  }

  Future<List<Chapter>> plan() async {
    final plan = await tool('get_citizenship_plan');
    acceptCheckpoint(plan['resume']);
    final sections = (plan['sections'] as List)
        .cast<Json>()
        .map(Chapter.new)
        .toList();
    if (sections.isEmpty) throw const Problem('No lessons available.');

    return sections;
  }

  Future<String> lesson(Chapter c) async {
    if (c.everyday != null) return jsonEncode(c.everyday!.data);
    if (c.activity) return c.note;
    final result = await tool('get_citizenship_lesson', {
      'material_id': c.id,
      'index': c.index,
    });
    return 'Selected material_id: ${c.id}, index: ${c.index}. Review note: ${c.note}\n${result["markdown"]}';
  }
}
