#pragma once
#include <stdbool.h>
#include <stdio.h>
#include <sys/sysctl.h>
#include <sys/utsname.h>

// Encore may override NSProcessInfo for callers under /containers/Bundle/Application/.
static inline bool encoreGrokVersionMatches(const char *product,const char *release) {
    unsigned major,minor;
    if (product && sscanf(product,"%u.%u",&major,&minor)==2)
        return major==16 && minor<=3;
    return release && sscanf(release,"%u.%u",&major,&minor)==2 && major==22 && minor<=3;
}
static inline bool encoreGrokHostMatches(void) {
    char product[64]={0};
    size_t n=sizeof product-1;
    if (sysctlbyname("kern.osproductversion",product,&n,NULL,0)!=0) product[0]=0;
    struct utsname u={0};
    return encoreGrokVersionMatches(product,uname(&u)==0 ? u.release : NULL);
}
