with open('lib/features/map/map_screen.dart', 'r', encoding='utf-8') as f:
    text = f.read()

# First, remove the previously incorrectly added _promptBuildBase at the very end of the file.
bad_prompt_start = text.find('void _promptBuildBase() {')
if bad_prompt_start != -1:
    text = text[:bad_prompt_start]

prompt_method = '''
  void _promptBuildBase() {
    if (_hasPromptedBase) return;
    _hasPromptedBase = true;
    
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        return AlertDialog(
          title: const Text('????? ?? ???? ??????!'),
          content: const Text('???? ???? ?????? ???????? ?????. ???? ?????? ?? ????? ?????? (?????? ?? ???? ?? 25 ?????).'),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(context);
                if (_lastPosition != null) {
                  _buildMainBase(LatLng(_lastPosition!.latitude, _lastPosition!.longitude));
                }
              },
              child: const Text('???? ??????? ????'),
            ),
          ],
        );
      },
    );
  }
'''

# Find the last closing brace of the file
last_brace = text.rfind('}')
if last_brace != -1:
    text = text[:last_brace] + prompt_method + '\n}\n'

with open('lib/features/map/map_screen.dart', 'w', encoding='utf-8') as f:
    f.write(text)
