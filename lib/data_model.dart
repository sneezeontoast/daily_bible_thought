class DataModel {
  final int index;
  final String name;
  final String description;
  final List<String> links;

  DataModel({
    required this.index,
    required this.name,
    required this.description,
    required this.links,
  });

  factory DataModel.fromJson(Map<String, dynamic> json) {
    return DataModel(
      index: json['index'],
      name: json['name'],
      description: json['description'],
      links: List<String>.from(json['links']),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'index': index,
      'name': name,
      'description': description,
      'links': links,
    };
  }
}
