// The only part of the library that knows the .xlsx format (OpenXLSX).
#include "xlsdata.h"

#include <OpenXLSX.hpp>

#include <algorithm>
#include <cstdlib>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <iterator>
#include <random>
#include <string>
#include <vector>

namespace fs = std::filesystem;
using std::string;

namespace {

char* give(const string& s) {
    char* r = static_cast<char*>(malloc(s.size() + 1));
    if (r) memcpy(r, s.c_str(), s.size() + 1);
    return r;
}

string field(const string& s) {
    string r;
    for (size_t i = 0; i < s.size(); i++) {
        if (s[i] == '\\' && i + 1 < s.size()) {
            char c = s[++i];
            r += c == 't' ? '\t' : c == 'n' ? '\n' : c;
        } else {
            r += s[i];
        }
    }
    return r;
}

struct TempFile {
    fs::path path;
    TempFile() {
        std::random_device rd;
        path = fs::temp_directory_path() / ("xlsdata_" + std::to_string(rd()) + std::to_string(rd()) + ".xlsx");
    }
    ~TempFile() {
        std::error_code ec;
        fs::remove(path, ec);
    }
};

void write(const string& in, const string& out, const string& cells) {
    using namespace OpenXLSX;
    XLDocument doc;
    doc.open(in);
    std::vector<string> names = doc.workbook().worksheetNames();
    size_t p = 0;
    while (p < cells.size()) {
        size_t q = cells.find('\n', p);
        if (q == string::npos) q = cells.size();
        std::vector<string> f;
        for (size_t a = p; a <= q;) {
            size_t b = std::min(cells.find('\t', a), q);
            f.push_back(field(cells.substr(a, b - a)));
            a = b + 1;
        }
        p = q + 1;
        if (f.size() == 1 && f[0].empty()) continue;
        if (f.size() != 5 || f[3].size() != 1) throw std::runtime_error("internal error: wrong cell record");
        string sheet = f[0].empty() ? names.at(0) : f[0];
        if (std::find(names.begin(), names.end(), sheet) == names.end()) throw std::runtime_error("unknown sheet <" + sheet + ">");
        XLCell c = doc.workbook().worksheet(sheet).cell(uint32_t(std::stoul(f[1])), uint16_t(std::stoul(f[2])));
        char t = f[3][0];
        if (t != 'r' && c.hasFormula())
            throw std::runtime_error("cell " + c.cellReference().address() + " in sheet <" + sheet + "> contains a formula");
        if (t == 'n' || t == 'r') c.value() = std::strtod(f[4].c_str(), nullptr);
        else if (t == 'b') c.value() = f[4] == "1";
        else if (t == 'e') c.value().clear();
        else c.value() = f[4];
    }
    doc.workbook().setFullCalculationOnLoad();
    doc.saveAs(out, XLForceOverwrite);
    doc.close();
}

}  // namespace

char* xd_write(const unsigned char* file, int size, const char* cells, char** result, int* resultSize) {
    *result = nullptr;
    *resultSize = 0;
    try {
        TempFile a, b;
        {
            std::ofstream o(a.path, std::ios::binary);
            o.write(reinterpret_cast<const char*>(file), size);
            if (!o) throw std::runtime_error("cannot write a temporary file");
        }
        write(a.path.string(), b.path.string(), cells);
        std::ifstream i(b.path, std::ios::binary);
        string data((std::istreambuf_iterator<char>(i)), std::istreambuf_iterator<char>());
        if (data.empty()) throw std::runtime_error("the Excel file could not be written");
        *result = static_cast<char*>(malloc(data.size()));
        if (!*result) throw std::bad_alloc();
        memcpy(*result, data.data(), data.size());
        *resultSize = int(data.size());
        return give("OK\n");
    } catch (const std::exception& e) {
        string m = e.what();
        for (char& c : m)
            if (c == '\n' || c == '\t') c = ' ';
        return give("ERROR\t0\t" + m + "\n");
    }
}
