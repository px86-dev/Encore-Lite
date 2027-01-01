#include "../../shims/runtime/ProtocolNames17.h"
#include <assert.h>

int main(void) {
    char name[64] = {0};
    assert(enc_protocol_text("NSCopying",name,sizeof name) == 12);
    assert(!strcmp(name,"So9NSCopying"));
    assert(enc_protocol_text("_TtP6Module5Proto_",name,sizeof name) == 13);
    assert(!memcmp(name,"6Module5Proto",13));
    assert(!enc_protocol_text("_TtP7Module5Proto_",name,sizeof name));
    assert(!enc_protocol_text("_TtP0A_",name,sizeof name));
    assert(!enc_protocol_text("NSCopying",name,8));
    assert(!enc_protocol_text(NULL,name,sizeof name));
    const char symbolic[] = {12,'A','0',0,1,'p','S','g'};
    assert(!enc_has_substitution(symbolic,sizeof symbolic));
    assert(enc_has_substitution("AA",2) && enc_has_substitution("0A",2));
    puts("Verified Swift protocol spellings and substitution boundaries");
}
