import 'dart:convert';
import 'package:http/http.dart' as http;

class ApiService {
  static const String baseUrl =
      'http://localhost:3001'; // Change to your API URL

  Future<Map<String, dynamic>> createBooking({
    required String userId,
    required String serviceId,
    required String bookingDate,
    required String bookingTime,
    String? notes,
    String? deliveryAddress,
    String? deliveryCity,
    String? deliveryNotes,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/bookings'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'userId': userId,
        'serviceId': serviceId,
        'bookingDate': bookingDate,
        'bookingTime': bookingTime,
        'notes': notes,
        'deliveryAddress': deliveryAddress?.trim(),
        'deliveryCity': deliveryCity?.trim(),
        'deliveryNotes': deliveryNotes?.trim(),
      }),
    );

    if (response.statusCode == 200) {
      return jsonDecode(response.body);
    } else {
      throw Exception('Failed to create booking');
    }
  }

  Future<List<dynamic>> getUserBookings(String userId) async {
    final response = await http.get(Uri.parse('$baseUrl/bookings/$userId'));

    if (response.statusCode == 200) {
      return jsonDecode(response.body);
    } else {
      throw Exception('Failed to load bookings');
    }
  }

  Future<Map<String, dynamic>> createReview({
    required String userId,
    required String providerId,
    required String bookingId,
    int? rating,
    String? reviewText,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/reviews'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'userId': userId,
        'providerId': providerId,
        'bookingId': bookingId,
        'rating': rating,
        'reviewText': reviewText,
      }),
    );

    if (response.statusCode == 200) {
      return jsonDecode(response.body);
    } else {
      throw Exception('Failed to create review');
    }
  }

  Future<Map<String, dynamic>> createSupportTicket({
    required String userId,
    required String subject,
    String? description,
    String? category,
    String? priority,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/support/tickets'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'userId': userId,
        'subject': subject,
        'description': description,
        'category': category,
        'priority': priority,
      }),
    );

    if (response.statusCode == 200) {
      return jsonDecode(response.body);
    } else {
      throw Exception('Failed to create ticket');
    }
  }

  Future<List<dynamic>> getUserTickets(String userId) async {
    final response = await http.get(
      Uri.parse('$baseUrl/support/tickets/$userId'),
    );

    if (response.statusCode == 200) {
      return jsonDecode(response.body);
    } else {
      throw Exception('Failed to load tickets');
    }
  }

  Future<Map<String, dynamic>> sendMessage({
    required String ticketId,
    required String senderId,
    required String message,
    required bool isAdmin,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/support/messages'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'ticketId': ticketId,
        'senderId': senderId,
        'message': message,
        'isAdmin': isAdmin,
      }),
    );

    if (response.statusCode == 200) {
      return jsonDecode(response.body);
    } else {
      throw Exception('Failed to send message');
    }
  }

  // Add more methods for payments, etc.
}
