#ifndef SOGDecodeShader_h
#define SOGDecodeShader_h

#import <simd/simd.h>

// Parameters for the GPU SOG decode kernel. All texture reads are raw integer
// texels (no sRGB / normalization), matching the byte values in the SOG planes.
struct SOGDecodeParams {
    unsigned int count;          // Number of splats

    simd_float3 meansMin;        // means mins (per axis)
    simd_float3 meansMax;        // means maxs (per axis)

    unsigned int version;        // SOG format version (2 or 3)
    unsigned int v3AlphaRotation; // 1 = pre-release v3: exp-map rotation in the alpha of means_l, means_u, scales

    unsigned int shDegree;       // 0 = no higher-order SH, else 1..3 (bands above 3 are dropped)
    unsigned int shNumCoeffs;    // coefficients per splat for shDegree (3, 8, or 15)
    unsigned int shFileCoeffs;   // coefficients per palette entry in the file (3, 8, 15, or 24)
    unsigned int shFloatsPerSplat; // shNumCoeffs * 3
    unsigned int shCentroidsWidth; // width (in texels) of the centroids texture
    unsigned int shEntriesPerRow;  // palette entries per centroids row (64)
    unsigned int splatTexWidth;    // width (in texels) of the per-splat textures
    unsigned int shPaletteCount;   // number of SH palette entries (indexed decode)
};

#endif /* SOGDecodeShader_h */
