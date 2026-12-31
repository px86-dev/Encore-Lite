// Convert a thin arm64 Mach-O's chained fixups to the pointer format iOS 13.4 dyld accepts.
// Usage: ios13-converter format2 INPUT OUTPUT
//        ios13-converter chain2 INPUT OUTPUT
#include "../../tweak/patcher/rewrite.h"

#include <filesystem>
#include <fstream>
#include <iostream>
#include <stdexcept>
#include <string>
#include <system_error>

namespace {

[[noreturn]] void fail(const std::string &message) { throw std::runtime_error(message); }

Bytes readFile(const std::string &path) {
    std::ifstream in(path, std::ios::binary);
    if (!in) fail("cannot open input: " + path);
    Bytes data;
    char buffer[65536];
    while (in) {
        in.read(buffer, sizeof buffer);
        const std::streamsize count = in.gcount();
        if (count > 0) data.insert(data.end(), reinterpret_cast<const uint8_t *>(buffer),
                                    reinterpret_cast<const uint8_t *>(buffer) + count);
    }
    if (!in.eof()) fail("cannot read input: " + path);
    return data;
}

void writeFile(const std::string &path, const Bytes &data) {
    std::ofstream out(path, std::ios::binary | std::ios::trunc);
    if (!out) fail("cannot open output: " + path);
    if (!data.empty()) out.write(reinterpret_cast<const char *>(data.data()), static_cast<std::streamsize>(data.size()));
    if (!out) fail("cannot write output: " + path);
    out.close();
    if (!out) fail("cannot close output: " + path);
}

void checkPaths(const std::string &input, const std::string &output) {
    const std::filesystem::path in(input), out(output);
    std::error_code ec;
    if (!std::filesystem::exists(in, ec) || ec) fail("cannot open input: " + input);
    if (std::filesystem::equivalent(in, out, ec) && !ec) fail("input and output are the same file");
    ec.clear();
    const std::filesystem::path canonicalInput = std::filesystem::weakly_canonical(in, ec);
    if (ec) fail("cannot resolve input path: " + input);
    ec.clear();
    const std::filesystem::path canonicalOutput = std::filesystem::weakly_canonical(out, ec);
    if (ec) fail("cannot resolve output path: " + output);
    if (canonicalInput == canonicalOutput) fail("input and output are the same file");
}

} // namespace

int main(int argc, char **argv) {
    if (argc != 4) {
        std::cerr << "usage: ios13-converter format2|chain2 INPUT OUTPUT\n";
        return 2;
    }
    const std::string command = argv[1], input = argv[2], output = argv[3];
    if (command != "format2" && command != "chain2") {
        std::cerr << "ios13-converter: unknown command: " << command << "\n";
        return 2;
    }
    try {
        checkPaths(input, output);
        Bytes data = readFile(input);
        if (command == "format2") data = encore_format2_fixups(std::move(data));
        else data = encore_format2_fixups(encore_chain_fixups(std::move(data)));
        writeFile(output, data);
        return 0;
    } catch (const std::exception &error) {
        std::cerr << "ios13-converter: " << error.what() << "\n";
        return 1;
    }
}
