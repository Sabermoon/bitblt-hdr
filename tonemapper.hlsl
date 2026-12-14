Texture2D<float4> src : register(t0);
RWTexture2D<float4> dest : register(u0);

cbuffer data : register(b0)
{
	float white_level;
	uint is_hdr;
	float3x3 transform;
}

float3 hue_preserving_tonemap(float3 color)
{
	float peak = max(max(color.r, color.g), max(color.b, 0.0));
	return peak > 1.0 ? color / peak : color;
}

float3 compress_to_sdr_gamut(float3 color)
{
	float luma = dot(color, float3(0.2126, 0.7152, 0.0722));
	float mapped_luma = saturate(luma);
	float3 chroma = color - luma.xxx;
	float chroma_scale = 1.0;

	if (chroma.r > 0.0)
		chroma_scale = min(chroma_scale, (1.0 - mapped_luma) / chroma.r);
	else if (chroma.r < 0.0)
		chroma_scale = min(chroma_scale, mapped_luma / -chroma.r);

	if (chroma.g > 0.0)
		chroma_scale = min(chroma_scale, (1.0 - mapped_luma) / chroma.g);
	else if (chroma.g < 0.0)
		chroma_scale = min(chroma_scale, mapped_luma / -chroma.g);

	if (chroma.b > 0.0)
		chroma_scale = min(chroma_scale, (1.0 - mapped_luma) / chroma.b);
	else if (chroma.b < 0.0)
		chroma_scale = min(chroma_scale, mapped_luma / -chroma.b);

	return mapped_luma.xxx + chroma * saturate(chroma_scale);
}

float3 linear_to_srgb(float3 color)
{
	color = max(color, 0.0);
	float3 low = 12.92 * color;
	float3 high = 1.055 * pow(color, 1.0 / 2.4) - 0.055;
	return lerp(low, high, step(0.0031308, color));
}

uint2 calc_dest_pos(float2 src, uint width, uint height)
{
    float2x2 rotation =
    {
        transform._11, transform._12,
        transform._21, transform._22,
    };

    float2 center = float2(width, height) / 2.0;
    float2 src_center = src + float2(0.5, 0.5);

    float2 transformed = mul(float3(src_center - center, 1), transform).xy;
    float2 rotated_zero = mul(-center, rotation);

    transformed += abs(rotated_zero);
    transformed -= float2(0.5, 0.5);

    return uint2(round(transformed));
}

[numthreads(16, 16, 1)]
void main(uint3 tid : SV_DispatchThreadID)
{
	uint width, height;
	src.GetDimensions(width, height);

	if (tid.x >= width || tid.y >= height)
	{
		return;
	}

	uint2 src_pos = tid.xy;
	uint2 dest_pos = calc_dest_pos(src_pos, width, height);
    
	float3 src_color = src[src_pos].rgb;
	
	if (is_hdr == 1)
	{
		// HDR duplication surfaces are scRGB linear: 1.0 represents 80 nits.
		float3 linear_color = src_color * (80.0 / max(white_level, 1.0));
		float3 mapped_color = hue_preserving_tonemap(linear_color);
		float3 gamut_mapped_color = compress_to_sdr_gamut(mapped_color);
		dest[dest_pos] = float4(linear_to_srgb(gamut_mapped_color), 1.0);
	}
	else
	{
		dest[dest_pos] = float4(src_color, 1.0);
	}
}
