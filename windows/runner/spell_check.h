#ifndef RUNNER_SPELL_CHECK_H_
#define RUNNER_SPELL_CHECK_H_

#include <flutter/binary_messenger.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <memory>

// LegacyChat: Windows' own spell checker (ISpellChecker, the one Edge and
// Notepad use) for the message box, on channel "legacychat/spellcheck".
//   check(text) -> [{start, end, suggestions: [..]}]   (UTF-16 offsets)
//   add(word)   -> adds to the user's Windows dictionary
std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
RegisterSpellCheckChannel(flutter::BinaryMessenger* messenger);

#endif  // RUNNER_SPELL_CHECK_H_
