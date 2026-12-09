import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const VetDoseApp());
}

const List<String> speciesList = [
  'Cow',
  'Buffalo',
  'Goat',
  'Sheep',
  'Pig',
  'Horse',
  'Poultry',
  'Dog',
  'Cat',
];

const List<String> administrationRoutes = [
  'Oral',
  'Intramuscular (IM)',
  'Intravenous (IV)',
  'Subcutaneous (SC)',
  'Intradermal',
  'Topical',
  'Intrauterine',
  'Intramammary',
  'Intranasal',
  'Inhalation',
  'Ophthalmic',
  'Otic',
  'Other',
];

class VetDoseApp extends StatelessWidget {
  const VetDoseApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Veterinary Drug Calculator',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
        useMaterial3: true,
      ),
      home: const DoseCalculator(),
    );
  }
}

class ActiveIngredient {
  final String name;
  final double concentration;
  final Map<String, double> doses;

  ActiveIngredient({
    required this.name,
    required this.concentration,
    required Map<String, double> doses,
  }) : doses = Map.unmodifiable(doses);

  Map<String, dynamic> toJson() => {
    'name': name,
    'concentration': concentration,
    'doses': doses,
  };

  factory ActiveIngredient.fromJson(Map<String, dynamic> json) {
    final rawDoses = Map<String, dynamic>.from(json['doses'] as Map? ?? {});

    return ActiveIngredient(
      name: json['name'] as String? ?? '',
      concentration: (json['concentration'] as num?)?.toDouble() ?? 0,
      doses: rawDoses.map(
        (key, value) => MapEntry(key, (value as num).toDouble()),
      ),
    );
  }
}

class Drug {
  final String name;
  final String route;
  final List<ActiveIngredient> ingredients;
  final String productDoseUnit;
  final String? referenceIngredientName;
  final Map<String, double> productDoses;

  Drug({
    required this.name,
    required this.route,
    required List<ActiveIngredient> ingredients,
    required this.productDoseUnit,
    required this.referenceIngredientName,
    required Map<String, double> productDoses,
  }) : ingredients = List.unmodifiable(ingredients),
       productDoses = Map.unmodifiable(productDoses);

  Map<String, dynamic> toJson() => {
    'name': name,
    'route': route,
    'ingredients': ingredients.map((i) => i.toJson()).toList(),
    'productDoseUnit': productDoseUnit,
    'referenceIngredientName': referenceIngredientName,
    'productDoses': productDoses,
  };

  factory Drug.fromJson(Map<String, dynamic> json) {
    final rawIngredients = json['ingredients'] as List? ?? [];

    final rawProductDoses = Map<String, dynamic>.from(
      json['productDoses'] as Map? ?? {},
    );

    return Drug(
      name: json['name'] as String? ?? '',
      route: json['route'] as String? ?? 'Other',
      ingredients: rawIngredients
          .whereType<Map>()
          .map(
            (item) =>
                ActiveIngredient.fromJson(Map<String, dynamic>.from(item)),
          )
          .toList(),
      productDoseUnit: json['productDoseUnit'] as String? ?? 'mL/kg',
      referenceIngredientName: json['referenceIngredientName'] as String?,
      productDoses: rawProductDoses.map(
        (key, value) => MapEntry(key, (value as num).toDouble()),
      ),
    );
  }
}

class DoseCalculator extends StatefulWidget {
  const DoseCalculator({super.key});

  @override
  State<DoseCalculator> createState() => _DoseCalculatorState();
}

class _DoseCalculatorState extends State<DoseCalculator> {
  final List<Drug> drugs = [];

  static const String _savedDrugsKey = 'vet_dose_calculator_saved_drugs_v1';

  bool _isLoadingDrugs = true;

  Drug? selectedDrug;

  String animal = 'Cow';
  String calculationMethod = 'product';

  final TextEditingController weightController = TextEditingController();

  double? calculatedVolume;
  List<double>? individualVolumes;
  bool? individualVolumesCompatible;
  String? calculationMessage;

  @override
  void initState() {
    super.initState();
    _loadSavedDrugs();
  }

  Future<void> _loadSavedDrugs() async {
    try {
      final preferences = await SharedPreferences.getInstance();

      final savedJson = preferences.getString(_savedDrugsKey);

      if (savedJson != null && savedJson.isNotEmpty) {
        final decoded = jsonDecode(savedJson) as List;

        final loadedDrugs = decoded
            .whereType<Map>()
            .map((item) => Drug.fromJson(Map<String, dynamic>.from(item)))
            .toList();

        if (mounted) {
          setState(() {
            drugs
              ..clear()
              ..addAll(loadedDrugs);
          });
        }
      }
    } catch (_) {
      if (mounted) {
        showMessage(
          'Could not load saved drugs. Your saved data may be damaged.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isLoadingDrugs = false);
      }
    }
  }

  Future<void> _saveDrugs() async {
    try {
      final preferences = await SharedPreferences.getInstance();

      final encoded = jsonEncode(drugs.map((drug) => drug.toJson()).toList());

      final saved = await preferences.setString(_savedDrugsKey, encoded);

      if (!saved && mounted) {
        showMessage('Drug changes could not be saved permanently.');
      }
    } catch (_) {
      if (mounted) {
        showMessage('Saving failed. Please try again.');
      }
    }
  }

  void showMessage(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  void clearResults() {
    calculatedVolume = null;
    individualVolumes = null;
    individualVolumesCompatible = null;
    calculationMessage = null;
  }

  String formatNumber(double value) => value.toStringAsFixed(3);

  // --------------------------------------------------
  // CALCULATION
  // --------------------------------------------------

  void calculate() {
    final weight = double.tryParse(weightController.text.trim());

    if (selectedDrug == null) {
      showMessage('Please select a drug.');
      return;
    }

    if (weight == null || !weight.isFinite || weight <= 0) {
      showMessage('Enter a valid positive body weight.');
      return;
    }

    final drug = selectedDrug!;

    if (calculationMethod == 'individual') {
      final volumes = <double>[];

      for (final ingredient in drug.ingredients) {
        final dose = ingredient.doses[animal];

        if (dose == null ||
            !dose.isFinite ||
            dose <= 0 ||
            ingredient.concentration <= 0) {
          showMessage(
            'A valid individual dose is missing for '
            '$animal for ${ingredient.name}.',
          );
          return;
        }

        final requiredMg = weight * dose;

        volumes.add(requiredMg / ingredient.concentration);
      }

      if (volumes.isEmpty) {
        showMessage('No active ingredients available.');
        return;
      }

      final minVolume = volumes.reduce((a, b) => a < b ? a : b);

      final maxVolume = volumes.reduce((a, b) => a > b ? a : b);

      final meanVolume = volumes.reduce((a, b) => a + b) / volumes.length;

      final close =
          meanVolume > 0 && (maxVolume - minVolume) / meanVolume <= 0.05;

      setState(() {
        clearResults();

        individualVolumes = volumes;
        individualVolumesCompatible = close;

        calculationMessage = close
            ? 'The calculated ingredient volumes are within 5% '
                  'of their mean. This is only a numerical comparison.'
            : 'The calculated ingredient volumes do not agree. '
                  'No common product volume has been recommended.';
      });
    } else {
      final productDose = drug.productDoses[animal];

      if (productDose == null || !productDose.isFinite || productDose <= 0) {
        showMessage(
          'A valid complete product dose has not been '
          'entered for $animal.',
        );
        return;
      }

      double volume;

      if (drug.productDoseUnit == 'mL/kg') {
        volume = weight * productDose;
      } else {
        final reference = drug.ingredients.where(
          (i) => i.name == drug.referenceIngredientName,
        );

        if (reference.isEmpty || reference.first.concentration <= 0) {
          showMessage('The reference ingredient is invalid.');
          return;
        }

        volume = (weight * productDose) / reference.first.concentration;
      }

      setState(() {
        clearResults();

        calculatedVolume = volume;

        calculationMessage = drug.productDoseUnit == 'mL/kg'
            ? 'Calculated using the complete product dose in mL/kg.'
            : 'Calculated using mg/kg of '
                  '${drug.referenceIngredientName}.';
      });
    }
  }

  // --------------------------------------------------
  // MANAGE ALL SAVED DRUGS
  // --------------------------------------------------

  void showManageDrugsDialog() {
    showDialog(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: const Text('Manage Saved Drugs'),
              content: SizedBox(
                width: 550,
                child: drugs.isEmpty
                    ? const Padding(
                        padding: EdgeInsets.all(20),
                        child: Text(
                          'No saved drugs available.\n'
                          'Use Add New Drug to add a drug.',
                          textAlign: TextAlign.center,
                        ),
                      )
                    : ListView.builder(
                        shrinkWrap: true,
                        itemCount: drugs.length,
                        itemBuilder: (context, index) {
                          final drug = drugs[index];

                          return Card(
                            margin: const EdgeInsets.only(bottom: 10),
                            child: ListTile(
                              title: Text(
                                drug.name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              subtitle: Text(
                                '${drug.route}\n'
                                '${drug.ingredients.length} active ingredient(s)',
                              ),
                              isThreeLine: true,
                              trailing: Wrap(
                                spacing: 0,
                                children: [
                                  IconButton(
                                    tooltip: 'Edit Drug',
                                    icon: const Icon(
                                      Icons.edit,
                                      color: Colors.blue,
                                    ),
                                    onPressed: () {
                                      Navigator.pop(dialogContext);

                                      showAddDrugDialog(existingDrug: drug);
                                    },
                                  ),
                                  IconButton(
                                    tooltip: 'Delete Drug',
                                    icon: const Icon(
                                      Icons.delete_outline,
                                      color: Colors.red,
                                    ),
                                    onPressed: () async {
                                      final confirm = await showDialog<bool>(
                                        context: context,
                                        builder: (confirmContext) {
                                          return AlertDialog(
                                            title: const Text('Delete Drug?'),
                                            content: Text(
                                              'Are you sure you want '
                                              'to delete ${drug.name}?',
                                            ),
                                            actions: [
                                              TextButton(
                                                onPressed: () {
                                                  Navigator.pop(
                                                    confirmContext,
                                                    false,
                                                  );
                                                },
                                                child: const Text('Cancel'),
                                              ),
                                              FilledButton(
                                                style: FilledButton.styleFrom(
                                                  backgroundColor: Colors.red,
                                                ),
                                                onPressed: () {
                                                  Navigator.pop(
                                                    confirmContext,
                                                    true,
                                                  );
                                                },
                                                child: const Text('Delete'),
                                              ),
                                            ],
                                          );
                                        },
                                      );

                                      if (confirm != true) {
                                        return;
                                      }

                                      if (!mounted) return;

                                      setState(() {
                                        if (selectedDrug == drug) {
                                          selectedDrug = null;
                                          clearResults();
                                        }

                                        drugs.remove(drug);
                                      });

                                      await _saveDrugs();

                                      if (dialogContext.mounted) {
                                        setDialogState(() {});
                                      }
                                    },
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
              actions: [
                TextButton(
                  onPressed: () {
                    Navigator.pop(dialogContext);
                  },
                  child: const Text('Close'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  // --------------------------------------------------
  // ADD / EDIT DRUG
  // --------------------------------------------------

  void showAddDrugDialog({Drug? existingDrug}) {
    final nameController = TextEditingController(
      text: existingDrug?.name ?? '',
    );

    String selectedRoute = existingDrug?.route ?? administrationRoutes.first;

    String productDoseUnit = existingDrug?.productDoseUnit ?? 'mL/kg';

    String? referenceIngredientName = existingDrug?.referenceIngredientName;

    final ingredientRows = <_IngredientControllers>[];

    if (existingDrug != null) {
      for (final ingredient in existingDrug.ingredients) {
        final row = _IngredientControllers();

        row.name.text = ingredient.name;

        row.concentration.text = ingredient.concentration.toString();

        for (final species in speciesList) {
          final dose = ingredient.doses[species];

          if (dose != null) {
            row.doses[species]!.text = dose.toString();
          }
        }

        ingredientRows.add(row);
      }
    } else {
      ingredientRows.add(_IngredientControllers());
    }

    final productDoseControllers = {
      for (final species in speciesList)
        species: TextEditingController(
          text: existingDrug?.productDoses[species]?.toString() ?? '',
        ),
    };

    void disposeControllers() {
      nameController.dispose();

      for (final row in ingredientRows) {
        row.dispose();
      }

      for (final controller in productDoseControllers.values) {
        controller.dispose();
      }
    }

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: Text(
                existingDrug == null
                    ? 'Add Veterinary Drug'
                    : 'Edit Veterinary Drug',
              ),
              content: SizedBox(
                width: 600,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextField(
                        controller: nameController,
                        decoration: const InputDecoration(
                          labelText: 'Drug / Brand Name',
                          border: OutlineInputBorder(),
                        ),
                      ),

                      const SizedBox(height: 14),

                      DropdownButtonFormField<String>(
                        value: selectedRoute,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Route of Administration',
                          border: OutlineInputBorder(),
                        ),
                        items: administrationRoutes.map((route) {
                          return DropdownMenuItem(
                            value: route,
                            child: Text(route),
                          );
                        }).toList(),
                        onChanged: (value) {
                          setDialogState(() {
                            selectedRoute = value ?? administrationRoutes.first;
                          });
                        },
                      ),

                      const SizedBox(height: 20),

                      const Text(
                        'Active Ingredients',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                        ),
                      ),

                      const SizedBox(height: 5),

                      const Text(
                        'Enter the concentration of each ingredient '
                        'in mg/mL and its dose for each species.',
                        style: TextStyle(fontSize: 12, color: Colors.black54),
                      ),

                      const SizedBox(height: 12),

                      ...List.generate(ingredientRows.length, (index) {
                        final row = ingredientRows[index];

                        return Card(
                          margin: const EdgeInsets.only(bottom: 12),
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        'Ingredient ${index + 1}',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                    if (ingredientRows.length > 1)
                                      IconButton(
                                        onPressed: () {
                                          setDialogState(() {
                                            final removed = ingredientRows
                                                .removeAt(index);

                                            if (referenceIngredientName ==
                                                removed.name.text.trim()) {
                                              referenceIngredientName = null;
                                            }

                                            removed.dispose();
                                          });
                                        },
                                        icon: const Icon(Icons.delete_outline),
                                      ),
                                  ],
                                ),

                                TextField(
                                  controller: row.name,
                                  decoration: const InputDecoration(
                                    labelText: 'Active Ingredient Name',
                                    border: OutlineInputBorder(),
                                  ),
                                  onChanged: (_) {
                                    setDialogState(() {});
                                  },
                                ),

                                const SizedBox(height: 10),

                                TextField(
                                  controller: row.concentration,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                        decimal: true,
                                      ),
                                  decoration: const InputDecoration(
                                    labelText: 'Concentration (mg/mL)',
                                    border: OutlineInputBorder(),
                                  ),
                                ),

                                const SizedBox(height: 14),

                                const Text(
                                  'Species-specific individual dose (mg/kg)',
                                  style: TextStyle(fontWeight: FontWeight.w600),
                                ),

                                const SizedBox(height: 8),

                                ...speciesList.map((species) {
                                  return Padding(
                                    padding: const EdgeInsets.only(bottom: 8),
                                    child: TextField(
                                      controller: row.doses[species],
                                      keyboardType:
                                          const TextInputType.numberWithOptions(
                                            decimal: true,
                                          ),
                                      decoration: InputDecoration(
                                        labelText: '$species dose (mg/kg)',
                                        border: const OutlineInputBorder(),
                                      ),
                                    ),
                                  );
                                }),
                              ],
                            ),
                          ),
                        );
                      }),

                      OutlinedButton.icon(
                        onPressed: () {
                          setDialogState(() {
                            ingredientRows.add(_IngredientControllers());
                          });
                        },
                        icon: const Icon(Icons.add),
                        label: const Text('Add Another Ingredient'),
                      ),

                      const Divider(height: 30),

                      const Text(
                        'Complete Product Dose',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                        ),
                      ),

                      const SizedBox(height: 10),

                      DropdownButtonFormField<String>(
                        value: productDoseUnit,
                        decoration: const InputDecoration(
                          labelText: 'Product Dose Basis',
                          border: OutlineInputBorder(),
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: 'mL/kg',
                            child: Text('mL/kg of complete product'),
                          ),
                          DropdownMenuItem(
                            value: 'mg/kg',
                            child: Text(
                              'mg/kg of selected reference ingredient',
                            ),
                          ),
                        ],
                        onChanged: (value) {
                          setDialogState(() {
                            productDoseUnit = value ?? 'mL/kg';
                          });
                        },
                      ),

                      if (productDoseUnit == 'mg/kg') ...[
                        const SizedBox(height: 12),

                        DropdownButtonFormField<String>(
                          value:
                              ingredientRows.any(
                                (r) =>
                                    r.name.text.trim() ==
                                    referenceIngredientName,
                              )
                              ? referenceIngredientName
                              : null,
                          decoration: const InputDecoration(
                            labelText: 'Reference Active Ingredient',
                            border: OutlineInputBorder(),
                          ),
                          items: ingredientRows
                              .where((r) => r.name.text.trim().isNotEmpty)
                              .map(
                                (r) => DropdownMenuItem(
                                  value: r.name.text.trim(),
                                  child: Text(r.name.text.trim()),
                                ),
                              )
                              .toList(),
                          onChanged: (value) {
                            setDialogState(() {
                              referenceIngredientName = value;
                            });
                          },
                        ),
                      ],

                      const SizedBox(height: 14),

                      const Text(
                        'Complete product dose for each species',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),

                      const SizedBox(height: 8),

                      ...speciesList.map((species) {
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: TextField(
                            controller: productDoseControllers[species],
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: InputDecoration(
                              labelText:
                                  '$species product dose ($productDoseUnit)',
                              border: const OutlineInputBorder(),
                            ),
                          ),
                        );
                      }),

                      const SizedBox(height: 8),

                      const Text(
                        'Leave a species dose blank if you do not '
                        'have a verified dose for that species. '
                        'The calculator will not calculate a dose '
                        'for a blank entry.',
                        style: TextStyle(fontSize: 12, color: Colors.black54),
                      ),
                    ],
                  ),
                ),
              ),

              actions: [
                TextButton(
                  onPressed: () {
                    Navigator.pop(dialogContext);
                    disposeControllers();
                  },
                  child: const Text('Cancel'),
                ),

                FilledButton(
                  onPressed: () async {
                    final drugName = nameController.text.trim();

                    if (drugName.isEmpty) {
                      showMessage('Enter the drug name.');
                      return;
                    }

                    final ingredients = <ActiveIngredient>[];

                    for (final row in ingredientRows) {
                      final ingredientName = row.name.text.trim();

                      final concentration = double.tryParse(
                        row.concentration.text.trim(),
                      );

                      if (ingredientName.isEmpty ||
                          concentration == null ||
                          !concentration.isFinite ||
                          concentration <= 0) {
                        showMessage(
                          'Enter a valid name and concentration '
                          'for every ingredient.',
                        );
                        return;
                      }

                      final doses = <String, double>{};

                      for (final species in speciesList) {
                        final value = row.doses[species]!.text.trim();

                        if (value.isEmpty) continue;

                        final dose = double.tryParse(value);

                        if (dose == null || !dose.isFinite || dose <= 0) {
                          showMessage(
                            'Enter a valid positive dose for '
                            '$species or leave it blank.',
                          );
                          return;
                        }

                        doses[species] = dose;
                      }

                      ingredients.add(
                        ActiveIngredient(
                          name: ingredientName,
                          concentration: concentration,
                          doses: doses,
                        ),
                      );
                    }

                    if (ingredients.isEmpty) {
                      showMessage('Add at least one ingredient.');
                      return;
                    }

                    final ingredientNames = ingredients
                        .map((i) => i.name.toLowerCase())
                        .toList();

                    if (ingredientNames.toSet().length !=
                        ingredientNames.length) {
                      showMessage('Ingredient names must be unique.');
                      return;
                    }

                    if (productDoseUnit == 'mg/kg' &&
                        (referenceIngredientName == null ||
                            !ingredients.any(
                              (i) => i.name == referenceIngredientName,
                            ))) {
                      showMessage('Select a valid reference ingredient.');
                      return;
                    }

                    final productDoses = <String, double>{};

                    for (final species in speciesList) {
                      final value = productDoseControllers[species]!.text
                          .trim();

                      if (value.isEmpty) continue;

                      final dose = double.tryParse(value);

                      if (dose == null || !dose.isFinite || dose <= 0) {
                        showMessage(
                          'Enter a valid positive product dose '
                          'for $species or leave it blank.',
                        );
                        return;
                      }

                      productDoses[species] = dose;
                    }

                    final newDrug = Drug(
                      name: drugName,
                      route: selectedRoute,
                      ingredients: ingredients,
                      productDoseUnit: productDoseUnit,
                      referenceIngredientName: productDoseUnit == 'mg/kg'
                          ? referenceIngredientName
                          : null,
                      productDoses: productDoses,
                    );

                    setState(() {
                      if (existingDrug == null) {
                        drugs.add(newDrug);
                      } else {
                        final index = drugs.indexOf(existingDrug);

                        if (index != -1) {
                          drugs[index] = newDrug;
                        }

                        if (selectedDrug == existingDrug) {
                          selectedDrug = newDrug;
                        }
                      }

                      clearResults();
                    });

                    await _saveDrugs();

                    if (!mounted) return;

                    if (dialogContext.mounted) {
                      Navigator.pop(dialogContext);
                    }

                    disposeControllers();
                  },
                  child: Text(
                    existingDrug == null ? 'Save Drug' : 'Update Drug',
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  // --------------------------------------------------
  // DISPOSE
  // --------------------------------------------------

  @override
  void dispose() {
    weightController.dispose();
    super.dispose();
  }

  // --------------------------------------------------
  // MAIN SCREEN
  // --------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final drug = selectedDrug;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Vet Dose Calculator'),
        backgroundColor: Colors.teal,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            onPressed: showManageDrugsDialog,
            icon: const Icon(Icons.medication_outlined),
            tooltip: 'Manage Saved Drugs',
          ),
          IconButton(
            onPressed: showAddDrugDialog,
            icon: const Icon(Icons.add),
            tooltip: 'Add Drug',
          ),
        ],
      ),

      body: SingleChildScrollView(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Veterinary Drug Calculator',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 23, fontWeight: FontWeight.bold),
            ),

            const SizedBox(height: 22),

            DropdownButtonFormField<String>(
              value: animal,
              decoration: const InputDecoration(
                labelText: 'Select Animal Species',
                border: OutlineInputBorder(),
              ),
              items: speciesList.map((species) {
                return DropdownMenuItem(value: species, child: Text(species));
              }).toList(),
              onChanged: (value) {
                setState(() {
                  animal = value ?? 'Cow';
                  clearResults();
                });
              },
            ),

            const SizedBox(height: 16),

            if (_isLoadingDrugs)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: LinearProgressIndicator(),
              ),

            DropdownButtonFormField<Drug>(
              value: drug,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Select Drug',
                border: OutlineInputBorder(),
              ),
              items: drugs.map((d) {
                return DropdownMenuItem(
                  value: d,
                  child: Text(d.name, overflow: TextOverflow.ellipsis),
                );
              }).toList(),
              onChanged: (value) {
                setState(() {
                  selectedDrug = value;
                  clearResults();
                });
              },
            ),

            if (drug != null) ...[
              const SizedBox(height: 14),

              Card(
                color: Colors.teal.shade50,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        drug.name,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),

                      const SizedBox(height: 8),

                      Row(
                        children: [
                          const Icon(Icons.medical_services_outlined, size: 19),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Route: ${drug.route}',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),

                      const Divider(),

                      const Text(
                        'Active Ingredients',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),

                      ...drug.ingredients.map((ingredient) {
                        return Padding(
                          padding: const EdgeInsets.only(top: 5),
                          child: Text(
                            '• ${ingredient.name}: '
                            '${formatNumber(ingredient.concentration)} mg/mL',
                          ),
                        );
                      }),

                      const Divider(),

                      Text(
                        'Individual doses for $animal',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),

                      ...drug.ingredients.map((ingredient) {
                        final dose = ingredient.doses[animal];

                        return Text(
                          '• ${ingredient.name}: '
                          '${dose == null ? "Not entered" : "${formatNumber(dose)} mg/kg"}',
                        );
                      }),

                      const SizedBox(height: 8),

                      Text(
                        'Product dose: '
                        '${drug.productDoses[animal] == null ? "Not entered" : "${formatNumber(drug.productDoses[animal]!)} ${drug.productDoseUnit}"}',
                      ),
                    ],
                  ),
                ),
              ),
            ],

            const SizedBox(height: 18),

            const Text(
              'Calculation Method',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),

            const SizedBox(height: 8),

            SegmentedButton<String>(
              segments: const [
                ButtonSegment(
                  value: 'individual',
                  label: Text('Individual'),
                  icon: Icon(Icons.science_outlined),
                ),
                ButtonSegment(
                  value: 'product',
                  label: Text('Product Dose'),
                  icon: Icon(Icons.medication_outlined),
                ),
              ],
              selected: {calculationMethod},
              onSelectionChanged: (selection) {
                setState(() {
                  calculationMethod = selection.first;
                  clearResults();
                });
              },
            ),

            const SizedBox(height: 10),

            Text(
              calculationMethod == 'individual'
                  ? 'Calculates a separate volume for each active ingredient. '
                        'The results must be reviewed; the calculator does not '
                        'recommend averaging different volumes.'
                  : 'Calculates the volume using the complete product dose '
                        'entered for the selected species.',
              style: const TextStyle(color: Colors.black54, fontSize: 12),
            ),

            const SizedBox(height: 16),

            TextField(
              controller: weightController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Body Weight (kg)',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.monitor_weight_outlined),
              ),
              onChanged: (_) {
                setState(clearResults);
              },
            ),

            const SizedBox(height: 20),

            FilledButton.icon(
              onPressed: drug == null ? null : calculate,
              icon: const Icon(Icons.calculate),
              label: const Text('Calculate Dose'),
              style: FilledButton.styleFrom(padding: const EdgeInsets.all(15)),
            ),

            // INDIVIDUAL CALCULATION RESULT
            if (individualVolumes != null && drug != null) ...[
              const SizedBox(height: 18),

              Card(
                color: individualVolumesCompatible == true
                    ? Colors.green.shade50
                    : Colors.orange.shade50,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Individual Ingredient Calculations',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 18,
                        ),
                      ),

                      const SizedBox(height: 10),

                      Text('Species: $animal'),
                      Text('Drug: ${drug.name}'),
                      Text('Route: ${drug.route}'),

                      const Divider(),

                      ...List.generate(drug.ingredients.length, (index) {
                        final ingredient = drug.ingredients[index];

                        final dose = ingredient.doses[animal]!;

                        final weight = double.parse(weightController.text);

                        final mg = weight * dose;

                        return Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                ingredient.name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                'Required amount: '
                                '${formatNumber(mg)} mg',
                              ),
                              Text(
                                'Calculated volume: '
                                '${formatNumber(individualVolumes![index])} mL',
                              ),
                            ],
                          ),
                        );
                      }),

                      const Divider(),

                      Text(
                        individualVolumesCompatible == true
                            ? 'Numerical comparison: volumes are within 5% '
                                  'of their mean.'
                            : 'Warning: ingredient volumes differ by more '
                                  'than 5%.',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),

                      if (calculationMessage != null) Text(calculationMessage!),
                    ],
                  ),
                ),
              ),
            ],

            // PRODUCT CALCULATION RESULT
            if (calculationMethod == 'product' &&
                calculatedVolume != null &&
                drug != null) ...[
              const SizedBox(height: 18),

              Card(
                color: Colors.teal.shade50,
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Product Dose Calculation',
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.bold,
                        ),
                      ),

                      const SizedBox(height: 12),

                      Text('Species: $animal'),
                      Text('Drug: ${drug.name}'),
                      Text('Route of Administration: ${drug.route}'),

                      const Divider(),

                      const Text('Calculated Product Volume'),

                      Text(
                        '${formatNumber(calculatedVolume!)} mL',
                        style: const TextStyle(
                          fontSize: 30,
                          fontWeight: FontWeight.bold,
                          color: Colors.teal,
                        ),
                      ),

                      const Divider(),

                      const Text(
                        'Amount of Each Active Ingredient Delivered',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),

                      ...drug.ingredients.map((ingredient) {
                        final mg = calculatedVolume! * ingredient.concentration;

                        final weight = double.parse(
                          weightController.text.trim(),
                        );

                        return Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            '${ingredient.name}: '
                            '${formatNumber(mg)} mg '
                            '(${formatNumber(mg / weight)} mg/kg)',
                          ),
                        );
                      }),

                      const Divider(),

                      Text(
                        calculationMessage ?? '',
                        style: const TextStyle(
                          color: Colors.black54,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],

            const SizedBox(height: 18),

            OutlinedButton.icon(
              onPressed: showManageDrugsDialog,
              icon: const Icon(Icons.settings),
              label: const Text('Manage All Saved Drugs'),
            ),

            const SizedBox(height: 10),

            OutlinedButton.icon(
              onPressed: showAddDrugDialog,
              icon: const Icon(Icons.add),
              label: const Text('Add New Drug'),
            ),

            const SizedBox(height: 18),

            const Text(
              'IMPORTANT: This calculator performs arithmetic only. '
              'It does not validate whether a drug, dose, route, species, '
              'combination or formulation is clinically appropriate. '
              'Enter only doses and concentrations verified from the '
              'product label or a reliable veterinary reference. '
              'The 5% volume comparison is not a safety or compatibility '
              'test. Confirm all calculations before administration.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.red, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}

// --------------------------------------------------
// INGREDIENT CONTROLLERS
// --------------------------------------------------

class _IngredientControllers {
  final name = TextEditingController();
  final concentration = TextEditingController();

  final Map<String, TextEditingController> doses = {
    for (final species in speciesList) species: TextEditingController(),
  };

  void dispose() {
    name.dispose();
    concentration.dispose();

    for (final controller in doses.values) {
      controller.dispose();
    }
  }
}
