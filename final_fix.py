with open('lib/features/map/map_screen.dart', 'r', encoding='utf-8') as f:
    text = f.read()

# Remove the broken method injected at the end
bad_prompt = text.find('void _promptBuildBase() {')
if bad_prompt != -1:
    text = text[:bad_prompt]

# Ensure we remove the stray closing brace at the very end
if text.strip().endswith('}'):
    # Wait, the file actually had a closing brace for the last class that I overwrote.
    # We should restore the original file from git and then reapply exactly!
    pass
