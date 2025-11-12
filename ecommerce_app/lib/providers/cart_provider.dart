// ================================
// lib/providers/cart_provider.dart
// ================================

import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';


/// ---------------------------
/// CART ITEM MODEL
/// ---------------------------
class CartItem {
  final String id;
  final String name;
  final double price;
  int quantity;

  CartItem({
    required this.id,
    required this.name,
    required this.price,
    this.quantity = 1,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'price': price,
        'quantity': quantity,
      };

  factory CartItem.fromJson(Map<String, dynamic> json) => CartItem(
        id: json['id'],
        name: json['name'],
        price: (json['price'] as num).toDouble(),
        quantity: json['quantity'],
      );
}

/// ---------------------------
/// CART PROVIDER
/// ---------------------------
class CartProvider with ChangeNotifier {
  List<CartItem> _items = [];
  String? _userId;
  StreamSubscription<User?>? _authSubscription;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _cartSubscription;

  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  List<CartItem> get items => _items;

  int get itemCount => _items.fold(0, (sum, item) => sum + item.quantity);

  double get totalPrice =>
      _items.fold(0.0, (sum, item) => sum + (item.price * item.quantity));

  /// ---------------------------
  /// CONSTRUCTOR
  /// ---------------------------
  CartProvider() {
    debugPrint('CartProvider initialized');

    // Listen to auth changes
    _authSubscription = _auth.authStateChanges().listen((user) {
      if (user == null) {
        _userId = null;
        _items = [];
        _cartSubscription?.cancel();
        debugPrint('User logged out, cart cleared.');
      } else {
        _userId = user.uid;
        _subscribeToCart();
        debugPrint('User logged in: $_userId');
      }
      notifyListeners();
    });
  }

  /// ---------------------------
  /// REAL-TIME CART LISTENER
  /// ---------------------------
  void _subscribeToCart() {
    if (_userId == null) return;

    _cartSubscription?.cancel();

    _cartSubscription = _firestore
        .collection('userCarts')
        .doc(_userId)
        .snapshots()
        .listen((doc) {
      if (doc.exists && doc.data()?['cartItems'] != null) {
        final List<dynamic> cartData = doc.data()!['cartItems'];
        _items = cartData.map((item) => CartItem.fromJson(item)).toList();
        debugPrint('Cart updated in real-time: ${_items.length} items');
      } else {
        _items = [];
      }
      notifyListeners();
    });
  }

  /// ---------------------------
  /// SAVE CART TO FIRESTORE
  /// ---------------------------
  Future<void> _saveCart() async {
    if (_userId == null) return;

    try {
      final cartData = _items.map((item) => item.toJson()).toList();
      await _firestore.collection('userCarts').doc(_userId).set({
        'cartItems': cartData,
      });
      debugPrint('Cart saved to Firestore');
    } catch (e) {
      debugPrint('Error saving cart: $e');
    }
  }

  /// ---------------------------
  /// PUBLIC METHODS
  /// ---------------------------
  void addItem(String id, String name, double price, [int quantity = 1]) {
    final index = _items.indexWhere((item) => item.id == id);

    if (index != -1) {
      _items[index].quantity += quantity;
    } else {
      _items.add(CartItem(id: id, name: name, price: price, quantity: quantity));
    }

    _saveCart();
    notifyListeners();
  }

  void removeItem(String id) {
    _items.removeWhere((item) => item.id == id);
    _saveCart();
    notifyListeners();
  }

  Future<void> clearCart() async {
    _items = [];
    if (_userId != null) {
      try {
        await _firestore.collection('userCarts').doc(_userId).set({'cartItems': []});
        debugPrint('Firestore cart cleared.');
      } catch (e) {
        debugPrint('Error clearing Firestore cart: $e');
      }
    }
    notifyListeners();
  }

  Future<void> placeOrder() async {
    if (_userId == null || _items.isEmpty) {
      throw Exception('Cart is empty or user is not logged in.');
    }

    try {
      final cartData = _items.map((item) => item.toJson()).toList();

      await _firestore.collection('orders').add({
        'userId': _userId,
        'items': cartData,
        'totalPrice': totalPrice,
        'itemCount': itemCount,
        'status': 'Pending',
        'createdAt': FieldValue.serverTimestamp(),
      });

      // Clear cart after placing order
      await clearCart();
    } catch (e) {
      debugPrint('Error placing order: $e');
      rethrow;
    }
  }

  @override
  void dispose() {
    _authSubscription?.cancel();
    _cartSubscription?.cancel();
    super.dispose();
  }
}
