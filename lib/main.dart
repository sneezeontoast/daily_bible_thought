import 'package:auto_size_text/auto_size_text.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:devotional_watch/data_model.dart';
import 'package:flutter/material.dart';

import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

Future<int> getCurrentIndex() async {
  final SharedPreferences prefs = await SharedPreferences.getInstance();
  return prefs.getInt("index") ?? 0;
}

Future<List<DataModel>> fetchNextFour() async {
  final SharedPreferences prefs = await SharedPreferences.getInstance();
  final currentIndex = await getCurrentIndex();

  // Check network connectivity
  var connectivityResult = await (Connectivity().checkConnectivity());
  bool isWifi = connectivityResult.contains(ConnectivityResult.wifi);

  List<DataModel> combinedItems = [];

  // Load previously saved data
  String? storedData = prefs.getString('devotional_data');
  if (storedData != null) {
    Iterable decoded = jsonDecode(storedData);
    combinedItems = decoded.map((e) => DataModel.fromJson(e)).toList();
  }

  if (isWifi) {
    try {
      final url = Uri.parse(
        'https://sneezeontoast.github.io/devotional_data.json',
      );
      final response = await http.get(url);

      if (response.statusCode != 200) {
        throw Exception('Failed to fetch data');
      }

      final List<dynamic> decoded = jsonDecode(response.body);

      final List<DataModel> fetchedItems = decoded
          .map((e) => DataModel.fromJson(e))
          .toList();

      final nextFourFetched = fetchedItems
          .where((item) => item.index >= currentIndex)
          .take(4)
          .toList();

      // Add new items, avoiding duplicates
      for (var item in nextFourFetched) {
        if (!combinedItems.any(
          (existingItem) => existingItem.index == item.index,
        )) {
          combinedItems.add(item);
        }
      }
      // Sort to maintain order if necessary
      combinedItems.sort((a, b) => a.index.compareTo(b.index));

      // Store updated data
      prefs.setString(
        'devotional_data',
        jsonEncode(combinedItems.map((e) => e.toJson()).toList()),
      );
    } catch (e) {
      debugPrint('Failed to fetch new data: $e');
      // If fetching fails, still return previously stored data
    }
  }

  return combinedItems;
}

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  // This widget is the root of your application.
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Flutter Demo',
      theme: ThemeData(colorScheme: .fromSeed(seedColor: Colors.deepOrange)),
      home: const MyHomePage(),
    );
  }
}

class MyHomePage extends StatefulWidget {
  const MyHomePage({super.key});

  @override
  State<MyHomePage> createState() => _MyHomePageState();
}

class _MyHomePageState extends State<MyHomePage> {
  DataModel? todaysDevotional;
  bool isTitlePage = true;

  void getTodaysDevotional() async {
    final dayIndex = await getCurrentIndex();
    final devotionals = await fetchNextFour();
    if (!mounted) return;
    setState(() {
      if (devotionals.isNotEmpty) {
        final safeIndex = dayIndex.clamp(0, devotionals.length - 1);
        todaysDevotional = devotionals[safeIndex];
      } else {
        todaysDevotional = null;
      }
    });
  }

  double responsiveFont(
    BuildContext context, {
    required double base,
    double min = 12,
    double max = 40,
  }) {
    final width = MediaQuery.of(context).size.width;
    final scale = width / 375; // iPhone reference width
    return (base * scale).clamp(min, max);
  }

  @override
  void initState() {
    getTodaysDevotional();
    super.initState();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final height = constraints.maxHeight;
          return SizedBox(
            height: height,
            width: width,
            child: GestureDetector(
              onTap: () {
                setState(() {
                  isTitlePage = !isTitlePage;
                });
              },

              // isTitlePage
              // ? (todaysDevotional?.name ?? "")
              // : (todaysDevotional?.description ?? ""),
              child: Stack(
                children: [
                  Image.asset(
                    'assets/background.jpeg',
                    fit: BoxFit.cover,
                    width: double.infinity,
                    height: double.infinity,
                  ),
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: SizedBox(
                      height: height,
                      width: width,
                      child: AutoSizeText(
                        isTitlePage
                            ? (todaysDevotional?.name ?? "")
                            : (todaysDevotional?.description ?? ""),
                        textAlign: TextAlign.center,

                        // KEY FIXES
                        softWrap: true,
                        wrapWords: false,
                        overflow: TextOverflow.visible,

                        // Give it ENOUGH lines so shrinking can occur
                        maxLines: 10,

                        style: const TextStyle(
                          fontSize: 300, // intentionally huge
                          height: 1.15,
                          fontWeight: FontWeight.w700,
                        ),

                        minFontSize: 10, // shrinking is allowed
                        stepGranularity: 1, // smoother shrinking
                      ),
                    ),
                  ),
                  Positioned(
                    bottom: 20,
                    right: 20,
                    child: Icon(
                      Icons.flip_camera_android_rounded,
                      color: Colors.white.withOpacity(0.8),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
