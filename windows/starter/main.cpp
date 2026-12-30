// The program "Cmpl Studio" at the top of the package for Windows: starts app\Cmpl Studio.exe with the same arguments.
// Windows needs the DLLs of Flutter beside the program that uses them, so the app has its own folder.

#include <windows.h>

#include <string>

namespace {

// Someone opens the program inside the ZIP file: Windows unpacks only this one file into a temporary folder.
const wchar_t *NotUnpacked() {
  switch (PRIMARYLANGID(::GetUserDefaultUILanguage())) {
    case LANG_GERMAN:
      return L"Der Ordner \u201Eapp\u201C fehlt neben diesem Programm. Bitte die ZIP-Datei zuerst vollst\u00E4ndig "
             L"entpacken und Cmpl Studio dann aus dem entpackten Ordner \u00F6ffnen.";
    case LANG_FRENCH:
      return L"Le dossier \u00AB\u00A0app\u00A0\u00BB est absent \u00E0 c\u00F4t\u00E9 de ce programme. "
             L"D\u00E9compressez d\u2019abord enti\u00E8rement le fichier ZIP, puis ouvrez Cmpl Studio depuis le "
             L"dossier d\u00E9compress\u00E9.";
    case LANG_ITALIAN:
      return L"Accanto a questo programma manca la cartella \u00ABapp\u00BB. Estrarre prima completamente il file ZIP, "
             L"poi aprire Cmpl Studio dalla cartella estratta.";
    case LANG_SPANISH:
      return L"Falta la carpeta \u00ABapp\u00BB junto a este programa. Descomprima primero todo el archivo ZIP y abra "
             L"despu\u00E9s Cmpl Studio desde la carpeta descomprimida.";
    default:
      return L"The folder \u201Capp\u201D is missing beside this program. Please unpack the ZIP file completely first, "
             L"then open Cmpl Studio from the unpacked folder.";
  }
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE, _In_opt_ HINSTANCE, _In_ wchar_t *arguments, _In_ int) {
  std::wstring self(32768, L'\0');
  self.resize(::GetModuleFileNameW(nullptr, &self[0], static_cast<DWORD>(self.size())));
  const std::wstring program = self.substr(0, self.find_last_of(L'\\') + 1) + L"app\\Cmpl Studio.exe";
  if (::GetFileAttributesW(program.c_str()) == INVALID_FILE_ATTRIBUTES) {
    ::MessageBoxW(nullptr, NotUnpacked(), L"Cmpl Studio", MB_OK | MB_ICONINFORMATION);
    return EXIT_FAILURE;
  }

  std::wstring command = L"\"" + program + L"\" " + arguments;
  STARTUPINFOW startup = {};
  startup.cb = sizeof(startup);
  PROCESS_INFORMATION process = {};
  if (!::CreateProcessW(program.c_str(), &command[0], nullptr, nullptr, FALSE, 0, nullptr, nullptr, &startup, &process)) {
    const DWORD error = ::GetLastError();
    wchar_t reason[1024] = L"";
    ::FormatMessageW(FORMAT_MESSAGE_FROM_SYSTEM | FORMAT_MESSAGE_IGNORE_INSERTS, nullptr, error, 0, reason,
                     ARRAYSIZE(reason), nullptr);
    ::MessageBoxW(nullptr, (program + L"\n\n" + reason).c_str(), L"Cmpl Studio", MB_OK | MB_ICONERROR);
    return EXIT_FAILURE;
  }
  // the window of the app may come to the front
  ::AllowSetForegroundWindow(process.dwProcessId);
  ::CloseHandle(process.hThread);
  ::CloseHandle(process.hProcess);
  return EXIT_SUCCESS;
}
