using System;

public interface INoiseSource
{
	double GetValue(double x, double y);
}

public class ImprovedNoise : INoiseSource
{
	private readonly int[] _p = new int[512];

	public ImprovedNoise(Random random)
	{
		int[] permutation = new int[256];
		for (int i = 0; i < 256; i++)
		{
			permutation[i] = i;
		}

		for (int i = 0; i < 256; i++)
		{
			int j = random.Next(256 - i) + i;
			int temp = permutation[i];
			permutation[i] = permutation[j];
			permutation[j] = temp;
			_p[i] = permutation[i];
			_p[i + 256] = permutation[i];
		}
	}

	public double GetValue(double x, double y)
	{
		double z = 0.0;
		int floorX = (int)Math.Floor(x);
		int floorY = (int)Math.Floor(y);

		int X = floorX & 255;
		int Y = floorY & 255;

		x -= Math.Floor(x);
		y -= Math.Floor(y);

		double u = Fade(x);
		double v = Fade(y);

		int A = _p[X] + Y;
		int AA = _p[A];
		int AB = _p[A + 1];
		int B = _p[X + 1] + Y;
		int BA = _p[B];
		int BB = _p[B + 1];

		return Lerp(v, Lerp(u, Grad(_p[AA], x, y, z), Grad(_p[BA], x - 1.0, y, z)),
					   Lerp(u, Grad(_p[AB], x, y - 1.0, z), Grad(_p[BB], x - 1.0, y - 1.0, z)));
	}

	private static double Fade(double t) => t * t * t * (t * (t * 6.0 - 15.0) + 10.0);
	private static double Lerp(double t, double a, double b) => a + t * (b - a);
	private static double Grad(int hash, double x, double y, double z)
	{
		int h = hash & 15;
		double u = h < 8 ? x : y;
		double v = h < 4 ? y : h == 12 || h == 14 ? x : z;
		return ((h & 1) == 0 ? u : -u) + ((h & 2) == 0 ? v : -v);
	}
}

public class PerlinNoise : INoiseSource
{
	private readonly ImprovedNoise[] _noiseLevels;
	private readonly int _levels;

	public PerlinNoise(Random random, int octaves = 8)
	{
		_levels = octaves;
		_noiseLevels = new ImprovedNoise[octaves];
		for (int i = 0; i < octaves; i++)
		{
			_noiseLevels[i] = new ImprovedNoise(random);
		}
	}

	public double GetValue(double x, double y)
	{
		double val = 0.0;
		double step = 1.0;
		for (int i = 0; i < _levels; i++)
		{
			val += _noiseLevels[i].GetValue(x / step, y / step) * step;
			step *= 2.0;
		}
		return val;
	}
}

public class Distort : INoiseSource
{
	private readonly INoiseSource _source;
	private readonly INoiseSource _distort;

	public Distort(INoiseSource source, INoiseSource distort)
	{
		_source = source;
		_distort = distort;
	}

	public double GetValue(double x, double y)
	{
		return _source.GetValue(x + _distort.GetValue(x, y), y);
	}
}
