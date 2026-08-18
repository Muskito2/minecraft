using Godot;
using System;

public partial class LevelGen : RefCounted
{
	public const int WATER_LEVEL = 32;

	public const byte AIR = 0;
	public const byte ROCK = 1;
	public const byte GRASS = 2;
	public const byte DIRT = 3;
	public const byte BEDROCK = 7;
	public const byte WATER = 8;
	public const byte SAND = 12;
	public const byte LOG = 17;
	public const byte LEAVES = 18;

	public void Generate(Node level, Callable onProgress, int seedVal = 1337)
	{
		var rng = new Random(seedVal);

		int w = (int)level.Get("width");
		int h = (int)level.Get("height");
		int d = (int)level.Get("depth");

		byte[] blocks = new byte[w * h * d];

		if (onProgress.Target != null)
			onProgress.Call("Generating level", "Raising terrain...", 10.0f);

		// 1. Génération de la Heightmap
		var d1 = new Distort(new PerlinNoise(rng, 8), new PerlinNoise(rng, 8));
		var d2 = new Distort(new PerlinNoise(rng, 8), new PerlinNoise(rng, 8));
		var p1 = new PerlinNoise(rng, 8);

		int[] heightMap = new int[w * d];
		double scale = 1.3;

		for (int x = 0; x < w; x++)
		{
			for (int z = 0; z < d; z++)
			{
				double n1 = d1.GetValue(x * scale, z * scale) / 8.0 - 8.0;
				double n2 = d2.GetValue(x * scale, z * scale) / 6.0 + 6.0;
				double n3 = p1.GetValue(x, z) / 8.0;

				if (n3 > 0.0)
					n2 = n1;

				double val = Math.Max(n1, n2) / 2.0;
				if (val < 0.0)
					val *= 0.8;

				heightMap[x + z * w] = (int)val + 36;
			}
		}

		if (onProgress.Target != null)
			onProgress.Call("Generating level", "Soiling...", 40.0f);

		// 2. Strates géologiques
		var soilNoise = new PerlinNoise(rng, 8);

		for (int x = 0; x < w; x++)
		{
			for (int z = 0; z < d; z++)
			{
				int dirtDepth = (int)(soilNoise.GetValue(x, z) / 24.0) - 4;
				int surfaceH = heightMap[x + z * w];
				int dirtH = surfaceH + dirtDepth;

				for (int y = 0; y < h; y++)
				{
					byte blockId = AIR;
					if (y == 0)
					{
						blockId = BEDROCK;
					}
					else if (y < dirtH)
					{
						blockId = ROCK;
					}
					else if (y < surfaceH)
					{
						blockId = DIRT;
					}
					else if (y == surfaceH)
					{
						blockId = (surfaceH <= WATER_LEVEL + 1) ? SAND : GRASS;
					}
					else if (y <= WATER_LEVEL)
					{
						blockId = WATER;
					}

					blocks[(y * d + z) * w + x] = blockId;
				}
			}
		}

		if (onProgress.Target != null)
			onProgress.Call("Generating level", "Planting trees...", 70.0f);

		// 3. Forêts et arbres
		PlantTrees(blocks, rng, heightMap, w, h, d);

		// Transfère directement le tableau natif généré à Level.gd
		level.Set("blocks", blocks);
	}

	private void PlantTrees(byte[] blocks, Random rng, int[] heightMap, int w, int h, int d)
	{
		int patchCount = (w * d) / 4000;

		for (int patch = 0; patch < patchCount; patch++)
		{
			int centerX = rng.Next(w);
			int centerZ = rng.Next(d);

			for (int attempt = 0; attempt < 20; attempt++)
			{
				int tx = centerX;
				int tz = centerZ;

				for (int step = 0; step < 20; step++)
				{
					tx += rng.Next(6) - rng.Next(6);
					tz += rng.Next(6) - rng.Next(6);

					if (tx < 0 || tz < 0 || tx >= w || tz >= d)
						continue;

					int ty = heightMap[tx + tz * w] + 1;
					int treeHeight = rng.Next(3) + 4; // 4 à 6 blocs
					bool canFit = true;

					// 1. Vérification d'encombrement (boîte englobante)
					for (int checkY = ty; checkY <= ty + 1 + treeHeight; checkY++)
					{
						int checkRadius = (checkY >= ty + 1 + treeHeight - 2) ? 2 : 1;

						for (int checkX = tx - checkRadius; checkX <= tx + checkRadius && canFit; checkX++)
						{
							for (int checkZ = tz - checkRadius; checkZ <= tz + checkRadius && canFit; checkZ++)
							{
								if (checkX >= 0 && checkY >= 0 && checkZ >= 0 && checkX < w && checkY < h && checkZ < d)
								{
									if (blocks[(checkY * d + checkZ) * w + checkX] != AIR)
										canFit = false;
								}
								else
								{
									canFit = false;
								}
							}
						}
					}

					// 2. Si l'espace est dégagé et posé sur de l'herbe valide
					if (canFit)
					{
						int groundIdx = ((ty - 1) * d + tz) * w + tx;
						if (blocks[groundIdx] == GRASS && ty < h - treeHeight - 1)
						{
							// L'herbe sous le tronc devient de la terre
							blocks[groundIdx] = DIRT;

							// Construction du feuillage
							for (int ly = ty - 3 + treeHeight; ly <= ty + treeHeight; ly++)
							{
								int yRel = ly - (ty + treeHeight); // de -3 à 0
								int radius = 1 - yRel / 2;         // 1 au sommet, 2 en bas

								for (int lx = tx - radius; lx <= tx + radius; lx++)
								{
									int dx = lx - tx;
									for (int lz = tz - radius; lz <= tz + radius; lz++)
									{
										int dz = lz - tz;

										// Élimination des coins selon la règle de Notch
										if (Math.Abs(dx) != radius || Math.Abs(dz) != radius || (rng.Next(2) != 0 && yRel != 0))
										{
											blocks[(ly * d + lz) * w + lx] = LEAVES;
										}
									}
								}
							}

							// Construction du tronc en bois
							for (int th = 0; th < treeHeight; th++)
							{
								blocks[((ty + th) * d + tz) * w + tx] = LOG;
							}
						}
					}
				}
			}
		}
	}
}
