import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'package:googleapis_auth/auth_io.dart' as auth;

class NotificationService {
  static Future<String> getAccessToken() async {
    final serviceAccountJson = {
      "type": "service_account",

      "project_id": "notification-fdde9",

      "private_key_id": "8cb6d76434c899609e422d356e37d99208876800",

      "private_key": "-----BEGIN PRIVATE KEY-----\nMIIEvQIBADANBgkqhkiG9w0BAQEFAASCBKcwggSjAgEAAoIBAQCuqCqUH+NCmQFf\nolZg/HbIVQaWo4ZY7VOp4/pLwBrd8pgUUCqwkLKMTn/KzAnerxaAoB1I8JKwq/ng\nIsfQ75+cCrZzfJaJ2Wi0Un4eD2bwfnEbNNYgPhlWtWQ65gZRVIe4GuNkma/Z6x+q\nm9l9rV34ub0Kyj0k8GCCpTKnQ0RVW5+7kLFUP/knrXgiraGNObAEyWi9PSPdoWCQ\nHQLROgECeFO5V6QFyBWQOMDCqvVIQpZGMXurUv36ONQ0AO4IaH+qK6USKeqOGET1\nnkYATVXC42p6fK6TdWW0b4oPU5jhy7LiDf8ILMOZ1Oe///EptmVavv1pMJUDMeNE\nzyg3NbXDAgMBAAECggEAKRK7EKJ/G0ZIIGlYzu4QMQRtzDcgfQEyz50hW3cN2mwW\nf5BquaMNmhlLzDE3kPqz3APLXz/T/2AyHxeOzf/MFTIfvgDqlfheuyk7J26P0rap\nerBuOp7f7pgxvfgiPDYYxJ7uItZRmHnGtKR5/SgsFTX40vTEdE9jItYel18mTrwd\nJc0EaiTMDK64C2oDPp+Jaq3WN8jreECo1GXfv4VWUIS7t1IvAPrsFhUqeSIjmU0Z\n+rdb+SX+2KrmzL/cv6ZOM2Lx3uC9x1sWmaaQ5qy6cj6yisk5To4gQqiT51ywRr5G\ncXkA8GaZ7WkZPSmem6BoM0mmgBfmgE1mFrZgnzs9QQKBgQDuUJtLZXu5OY1TDY87\nFSMTArtOLlufzWnd6PYgZJed3/NSpQvo2DBWCJz89CG7QnIfM3kjuOp1arrOZ+CS\nNz9PUu68pBeDCl8OMQJIK5osbzZSlsm/RY5NlhK0axLFQkAaQr5On87M5twfN9Tm\nANxETo0gSOtv1nBX+J2jZ98PqQKBgQC7njc0g5Nx76yXMaeO6+qg0yjdZ6DQYqs7\n3/sp03fVhEVqY3Z7JGRN9s+liaA0DWCF04MDOaroqE/8xF/8JifUSnZK7srm8ru0\ny7MBIeDJzPrRK7nG2E9tarC1OBOE9zS8tFDpUy4FP+kxI9wuWl4V0vUsOqyNSSDZ\nKl3ptUutiwKBgQC7DanW1CD4kaPLvKjfxwdwtIQwKVLha2ndNC1733jiAhYKmGFw\nsb++x6PxJ+4R/WV1+ADteQcOgmd9+yrZmWOn74BTsLiDsnBJw033N8Ibfm81BAX2\ni7HWVCT6V9Cz4/xMoHafX/ACBHJiToBcx/Ab7Uv4O0QQ1E/5vLp+t9jtgQKBgFK0\nqi1SGztMpk54Kx8LzIBc1VTUi8WQ2V8pm3SSre7Hwjnl4qLiJf1gYaTdiGupwfT8\ninJvh3HMUIZiotVqlIA22vKpVXR9aFWIvj4viwIqhB6VIe4QCON49rDMKX6h4vOU\noV5Ztp3F0KxC3JrqZzNDraRzsQEPTZWt4XxW2SeFAoGABK6R4RlJx09IageBTEPY\n6ak063GioEHpOv5T2G0H6RtaFUrY7MBjVdjwoZ3yFaxGNrwke8mzJlxx5xkKurs0\nKbDX/C1yn8RFUNZDkVId0zGvBx9zUEuZdMuV8jjY2sab/oVmw7t19dvyNRLnSEq4\nae6V27NejXWwBryKW5IJtl8=\n-----END PRIVATE KEY-----\n",

      "client_email": "hussein@notification-fdde9.iam.gserviceaccount.com",

      "client_id": "106089699404255353209",

      "auth_uri": "https://accounts.google.com/o/oauth2/auth",

      "token_uri": "https://oauth2.googleapis.com/token",

      "auth_provider_x509_cert_url":
          "https://www.googleapis.com/oauth2/v1/certs",

      "client_x509_cert_url": "https://www.googleapis.com/robot/v1/metadata/x509/hussein%40notification-fdde9.iam.gserviceaccount.com",

      "universe_domain": "googleapis.com",
    };

    List<String> scopes = [
      "https://www.googleapis.com/auth/userinfo.email",

      "https://www.googleapis.com/auth/firebase.database",

      "https://www.googleapis.com/auth/firebase.messaging",
    ];

    http.Client client = await auth.clientViaServiceAccount(
      auth.ServiceAccountCredentials.fromJson(serviceAccountJson),

      scopes,
    );

    auth.AccessCredentials credentials = await auth
        .obtainAccessCredentialsViaServiceAccount(
          auth.ServiceAccountCredentials.fromJson(serviceAccountJson),

          scopes,

          client,
        );

    client.close();

    return credentials.accessToken.data;
  }

  static Future<void> sendNotification(
    String deviceToken,
    String title,
    String body,
  ) async {
    final String accessToken = await getAccessToken();

    String endpointFCM =
        'https://fcm.googleapis.com/v1/projects/notification-fdde9/messages:send';

    final Map<String, dynamic> message = {
      "message": {
        "token": deviceToken,

        "notification": {"title": title, "body": body},

        "data": {"route": "serviceScreen"},
      },
    };

    final http.Response response = await http.post(
      Uri.parse(endpointFCM),

      headers: {
        'Content-Type': 'application/json',

        'Authorization': 'Bearer $accessToken',
      },

      body: jsonEncode(message),
    );

    if (response.statusCode == 200) {
      debugPrint('Notification sent successfully');
    } else {
      debugPrint('❌ Failed to send notification: ${response.statusCode}');

      debugPrint('📦 Error Body: ${response.body}');
    }
  }
}
