import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'connected_state_test.dart' show stateWith, defaults, json;
import 'connected_ui_test.dart' show app;

void main() {
  testWidgets(
    'phone invitation validates and sends directly to the recipient',
    (tester) async {
      final requests = <http.Request>[];
      final s =
          stateWith((r) async {
              requests.add(r);
              if (r.method == 'POST' &&
                  r.url.path.endsWith('/peer-connections')) {
                return json({
                  'id': 'c',
                  'status': 'pending',
                  'requested_by': 'sender',
                }, 201);
              }
              if (r.method == 'GET' &&
                  r.url.path.endsWith('/peer-connections')) {
                return json({
                  'items': [
                    {
                      'id': 'c',
                      'peer_id': 'recipient',
                      'display_name': 'Recipient',
                      'requested_by': 'sender',
                      'status': 'pending',
                    },
                  ],
                });
              }
              return defaults(r);
            })
            ..signedIn = true
            ..principalId = 'sender'
            ..route = 'peers';
      await tester.pumpWidget(app(s));
      expect(find.text('Invite by phone'), findsOneWidget);
      await tester.tap(find.text('Invite by phone'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), '123');
      await tester.tap(find.text('Send invitation'));
      await tester.pumpAndSettle();
      expect(
        find.text('Enter a valid 10-digit Indian mobile number.'),
        findsOneWidget,
      );
      expect(requests, isEmpty);
      await tester.enterText(find.byType(TextFormField), '+91 83170 11001');
      await tester.tap(find.text('Send invitation'));
      await tester.pumpAndSettle();
      final post = requests.singleWhere((r) => r.method == 'POST');
      expect(post.url.path, '/api/v1/peer-connections');
      expect(jsonDecode(post.body), {'phone': '+918317011001'});
      expect(find.text('Invitation sent'), findsWidgets);
      expect(
        find.text('Waiting for this person to accept your invitation.'),
        findsOneWidget,
      );
      expect(find.text('Accept request'), findsNothing);
      s.dispose();
    },
  );
  testWidgets(
    'recipient sees accept and decline and can accept a phone invitation',
    (tester) async {
      final requests = <http.Request>[];
      final s =
          stateWith((r) async {
              requests.add(r);
              return defaults(r);
            })
            ..signedIn = true
            ..principalId = 'recipient'
            ..route = 'peers'
            ..connectionRows = [
              {
                'id': 'c',
                'peer_id': 'sender',
                'display_name': 'Sender',
                'requested_by': 'sender',
                'status': 'pending',
              },
            ];
      await tester.pumpWidget(app(s));
      expect(
        find.text('This person wants to connect with you.'),
        findsOneWidget,
      );
      expect(find.text('Decline'), findsOneWidget);
      await tester.ensureVisible(find.text('Accept request'));
      await tester.tap(find.text('Accept request'));
      await tester.pumpAndSettle();
      expect(
        requests.any(
          (r) =>
              r.method == 'POST' &&
              r.url.path == '/api/v1/peer-connections/c/accept',
        ),
        isTrue,
      );
      s.dispose();
    },
  );
  testWidgets(
    'unavailable recipient error stays in the dialog without false success',
    (tester) async {
      final s =
          stateWith(
              (r) async => json({
                'error': {
                  'code': 'PEER_UNAVAILABLE',
                  'message': 'No available account found for this number. Check the number and ask your peer to sign up first.',
                },
              }, 404),
            )
            ..signedIn = true
            ..principalId = 'sender'
            ..route = 'peers';
      await tester.pumpWidget(app(s));
      await tester.tap(find.text('Invite by phone'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), '9876543211');
      await tester.tap(find.text('Send invitation'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.textContaining('No available account found'), findsWidgets);
      expect(find.text('Invitation sent'), findsNothing);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      s.dispose();
    },
  );
  test(
    'successful invitation remains successful when inbox refresh fails',
    () async {
      final s =
          stateWith(
              (r) async => r.method == 'POST'
                  ? json({
                      'id': 'c',
                      'status': 'pending',
                      'requested_by': 'sender',
                    }, 201)
                  : json({
                      'error': {'message': 'Temporary read failure'},
                    }, 503),
            )
            ..signedIn = true
            ..principalId = 'sender';
      expect(await s.sendPhoneInvitation('8317011001'), isTrue);
      expect(s.error, contains('Invitation sent'));
      s.dispose();
    },
  );
  test('opening Peers loads current incoming invitations', () async {
    final s =
        stateWith(
            (r) async => json({
              'items': [
                {
                  'id': 'c',
                  'status': 'pending',
                  'requested_by': 'other',
                  'display_name': 'Other',
                },
              ],
            }),
          )
          ..signedIn = true
          ..principalId = 'recipient';
    s.go('peers');
    await pumpEventQueue();
    expect(s.connectionRows.single['id'], 'c');
    s.dispose();
  });
}
