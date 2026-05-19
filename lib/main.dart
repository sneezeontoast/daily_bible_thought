import 'package:auto_size_text/auto_size_text.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:devotional_watch/data_model.dart';
import 'package:devotional_watch/pwa_install.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'dart:convert';
import 'dart:async';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wear/wear.dart';

Future<int> getCurrentIndex() async {
  // Index is based on calendar days since the base date.
  // If 2026-02-08 is index 1, then 2026-02-07 is index 0.
  DateTime baseDate = DateTime(2026, 2, 7);
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final diffDays = today.difference(baseDate).inDays;
  return diffDays < 0 ? 0 : diffDays;
}

List<DataModel> parseDataModels(String jsonString) {
  final List<dynamic> decoded = jsonDecode(jsonString);
  return decoded.map((e) => DataModel.fromJson(e)).toList();
}

Future<http.Response> fetchWithRetry(
  Uri url, {
  int maxAttempts = 2,
  Duration timeout = const Duration(seconds: 15),
}) async {
  Object? lastError;
  for (int attempt = 1; attempt <= maxAttempts; attempt++) {
    try {
      return await http.get(url).timeout(timeout);
    } catch (e) {
      lastError = e;
      if (attempt < maxAttempts) {
        await Future.delayed(const Duration(milliseconds: 500));
      }
    }
  }
  throw lastError ?? Exception('Unknown network error');
}

Future<List<DataModel>> fetchNextFour() async {
  final SharedPreferences prefs = await SharedPreferences.getInstance();
  final currentIndex = await getCurrentIndex();

  // Check network connectivity
  final connectivityResult = await Connectivity().checkConnectivity();
  final hasConnection = connectivityResult.any(
    (result) =>
        result == ConnectivityResult.wifi ||
        result == ConnectivityResult.mobile,
  );

  List<DataModel> combinedItems = [];

  // Load previously saved data
  String? storedData = prefs.getString('devotional_data');
  if (storedData != null) {
    Iterable decoded = jsonDecode(storedData);
    combinedItems = decoded.map((e) => DataModel.fromJson(e)).toList();
  }

  if (hasConnection) {
    try {
      final url = Uri.parse(
        'https://sneezeontoast.github.io/devotional_data.json',
      );
      final response = await fetchWithRetry(url);

      if (response.statusCode != 200) {
        throw Exception('Failed to fetch data');
      }

      final List<DataModel> fetchedItems = await compute(
        parseDataModels,
        response.body,
      );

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
      title: 'Daily Bible Thought',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepOrange),
      ),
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
  bool isLoading = true;
  String? loadError;
  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;

  Future<void> askToDownload() async {

    if (!mounted) return;
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          backgroundColor: Colors.deepOrange.shade100,
          title: const Text("Want to install?"),
          content: const Text(
            "In order to have a more seamless and accessible interface you may want to install this app.",
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text("Ok"),
            ),
            ElevatedButton(
              onPressed: () {
                triggerPwaInstall();
                Navigator.pop(context);
              },
              child: const Text("Install"),
            ),
          ],
        );
      },
    );
  }

  bool _needsScroll({
    required String text,
    required TextStyle style,
    required double maxWidth,
    required double maxHeight,
  }) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
      maxLines: null,
    )..layout(maxWidth: maxWidth);

    return painter.height > maxHeight;
  }

  void getTodaysDevotional() async {
    setState(() {
      isLoading = true;
      loadError = null;
    });
    final dayIndex = await getCurrentIndex();
    final devotionals = await fetchNextFour();
    if (!mounted) return;
    setState(() {
      isLoading = false;
      if (devotionals.isNotEmpty) {
        final match = devotionals.cast<DataModel?>().firstWhere(
          (item) => item?.index == dayIndex,
          orElse: () => null,
        );
        todaysDevotional = match ?? devotionals.first;
      } else {
        todaysDevotional = null;
        loadError = 'No data yet. Connect to Wi-Fi or phone and try again.';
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

  void shouldDownload() async {
    SharedPreferences prefs = await SharedPreferences.getInstance();

    if (prefs.getBool("showPopup") ?? true) {
      prefs.setBool("showPopup", false);
      await Future.delayed(const Duration(seconds: 4));
      askToDownload();
    }
  }

  @override
  void initState() {
    super.initState();
    getTodaysDevotional();
    _connectivitySub = Connectivity().onConnectivityChanged.listen((results) {
      final hasConnection = results.any(
        (result) => result != ConnectivityResult.none,
      );
      if (hasConnection) {
        getTodaysDevotional();
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      shouldDownload();
    });
  }

  @override
  void dispose() {
    _connectivitySub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      return SafeArea(
        child: WatchShape(
          builder: (context, shape, _) {
            final isRound = shape == WearShape.round;
            final contentInset = EdgeInsets.all(
              isRound
                  ? constraints.maxWidth * 0.06
                  : constraints.maxWidth * 0.04,
            );

            return Scaffold(
              drawer: Drawer(
                child: ListView(
                  padding: EdgeInsets.all(8.0),
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(8.0),
                      child: Text(
                        'Menu',
                        style: TextStyle(
                          fontSize: 30,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    Divider(),
                    ListTile(
                      leading: Icon(Icons.download),
                      title: Text('Install App'),
                      onTap: () {
                        Navigator.pop(context);
                        askToDownload();
                      },
                    ),
                  ],
                ),
              ),
              body: GestureDetector(
                onTap: () {
                  setState(() {
                    isTitlePage = !isTitlePage;
                  });
                },
                onHorizontalDragEnd: (_) {
                  setState(() {
                    isTitlePage = !isTitlePage;
                  });
                },
                onVerticalDragEnd: (_) {
                  setState(() {
                    isTitlePage = !isTitlePage;
                  });
                },
                child: LayoutBuilder(
                  builder: (context, bodyConstraints) {
                    final size = bodyConstraints.biggest;
                    final diameter = size.shortestSide;
                    final isRoundSafePad = isRound ? diameter * 0.12 : 0.0;
                    final safePad =
                        EdgeInsets.all(isRoundSafePad) + contentInset;
                    final textBoxSize =
                        size.shortestSide - (safePad.horizontal);
                    final displayText = isLoading
                        ? "Loading..."
                        : (loadError ??
                              (isTitlePage
                                  ? (todaysDevotional?.name ?? "")
                                  : (todaysDevotional?.description ?? "")));
                    const minTextStyle = TextStyle(
                      fontSize: 15,
                      height: 1.15,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                      shadows: [
                        Shadow(
                          color: Colors.black54,
                          offset: Offset(0, 1),
                          blurRadius: 4,
                        ),
                      ],
                    );
                    final shouldScroll = _needsScroll(
                      text: displayText,
                      style: minTextStyle,
                      maxWidth: textBoxSize,
                      maxHeight: textBoxSize,
                    );

                    return Stack(
                      fit: StackFit.expand,
                      children: [
                        Positioned.fill(
                          child: Image.asset(
                            'assets/background.jpeg',
                            fit: BoxFit.cover,
                          ),
                        ),
                        Padding(
                          padding: safePad,
                          child: Center(
                            child: SizedBox(
                              width: textBoxSize,
                              height: textBoxSize,
                              child: Center(
                                child: shouldScroll
                                    ? ListView(
                                        children: [
                                          Text(
                                            displayText,
                                            textAlign: TextAlign.center,
                                            style: minTextStyle,
                                          ),
                                        ],
                                      )
                                    : AutoSizeText(
                                        displayText,
                                        textAlign: TextAlign.center,
                                        softWrap: true,
                                        wrapWords: false,
                                        style: const TextStyle(
                                          fontSize: 300,
                                          height: 1.15,
                                          fontWeight: FontWeight.w700,
                                          color: Colors.white,
                                          shadows: [
                                            Shadow(
                                              color: Colors.black54,
                                              offset: Offset(0, 1),
                                              blurRadius: 4,
                                            ),
                                          ],
                                        ),
                                        minFontSize: 15,
                                        stepGranularity: 1,
                                      ),
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          right: safePad.right,
                          bottom: safePad.bottom,
                          child: Icon(
                            Icons.flip_camera_android_rounded,
                            color: Colors.white.withValues(alpha: 0.9),
                            size: 20,
                          ),
                        ),
                        Positioned(
                          left: safePad.left,
                          bottom: safePad.bottom,
                          child: IconButton(
                            onPressed: () {
                              Scaffold.of(context).openDrawer();
                            },
                            icon: Icon(
                              Icons.menu,
                              color: Colors.white.withValues(alpha: 0.9),
                              size: 20,
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            );
          },
        ),
      );
    },
  );
}
