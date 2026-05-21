import 'dart:async';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';
import '../models/command_model.dart';

class CommandService {
  static const String _commandsKey = 'commands_v1';
  
  final Map<String, CommandModel> _commands = {};
  final StreamController<CommandModel> _commandExecuted = 
      StreamController<CommandModel>.broadcast();

  Stream<CommandModel> get onCommandExecuted => _commandExecuted.stream;

  Future<void> sendCommand(CommandModel command) async {
    _commands[command.id] = command;
    await _persistCommands();
    
    // Simulate command execution after 2 seconds
    await Future.delayed(const Duration(seconds: 2));
    final executed = command.copyWith(
      status: CommandStatus.delivered,
    );
    _commands[command.id] = executed;
    _commandExecuted.add(executed);
    
    // Simulate final execution after 3 more seconds
    await Future.delayed(const Duration(seconds: 3));
    final completed = command.copyWith(
      status: CommandStatus.executed,
      executedAt: DateTime.now(),
      response: 'Command executed successfully',
    );
    _commands[command.id] = completed;
    _commandExecuted.add(completed);
    await _persistCommands();
  }

  Future<void> failCommand(String commandId, String reason) async {
    final cmd = _commands[commandId];
    if (cmd == null) return;
    
    final failed = cmd.copyWith(
      status: CommandStatus.failed,
      response: 'Failed: $reason',
    );
    _commands[commandId] = failed;
    _commandExecuted.add(failed);
    await _persistCommands();
  }

  List<CommandModel> getCommandsForVehicle(String vehicleId) {
    return _commands.values
        .where((c) => c.vehicleId == vehicleId)
        .toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  CommandModel? getCommand(String id) => _commands[id];

  Future<void> _persistCommands() async {
    final prefs = await SharedPreferences.getInstance();
    final json = jsonEncode(
      _commands.values.map((c) => c.toJson()).toList(),
    );
    await prefs.setString(_commandsKey, json);
  }

  Future<void> loadCommands() async {
    final prefs = await SharedPreferences.getInstance();
    final json = prefs.getString(_commandsKey);
    if (json != null) {
      final list = jsonDecode(json) as List<dynamic>;
      for (final item in list) {
        final command = CommandModel.fromJson(item as Map<String, dynamic>);
        _commands[command.id] = command;
      }
    }
  }

  void clearLocalMemory() {
    _commands.clear();
  }

  void dispose() {
    _commandExecuted.close();
  }
}