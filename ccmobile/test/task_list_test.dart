import 'package:flutter_test/flutter_test.dart';
import 'package:chitchat/features/chats/widgets/task_list.dart';

void main() {
  test('the shopping example becomes a title and seven tasks', () {
    const text = 'paballow go to shopping and kgaogelo wants cake,socks,water, sugar,pills, shitrt, powder milk';
    expect(looksLikeTaskList(text), isTrue);
    final d = parseTaskText(text);
    expect(d.title, 'paballow go to shopping and kgaogelo wants');
    expect(d.items, ['cake', 'socks', 'water', 'sugar', 'pills', 'shitrt', 'powder milk']);
  });

  test('a title before a colon, and "and" before the last item', () {
    final d = parseTaskText('Groceries: bread, eggs, milk, and jam.');
    expect(d.title, 'Groceries');
    expect(d.items, ['bread', 'eggs', 'milk', 'jam']);
  });

  test('a short first part is a task, not a title', () {
    final d = parseTaskText('bread, eggs, milk, jam');
    expect(d.title, '');
    expect(d.items, ['bread', 'eggs', 'milk', 'jam']);
    expect(looksLikeTaskList('a, b'), isFalse);
  });
}
