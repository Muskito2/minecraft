using Godot;
using System;
using System.Collections.Generic;
using System.Threading.Tasks;

public partial class Chunk : MeshInstance3D
{
	public struct ChunkMeshData
	{
		public Vector3[] Vertices;
		public Vector2[] UVs;
		public Color[] Colors;
		public bool HasGeometry => Vertices != null && Vertices.Length > 0;
	}

	// Référence mémoire globale partagée pour éviter toute copie interop GC/GDScript
	public static byte[] WorldBlocks;

	public Node LevelNode;
	public Vector3I ChunkPos;
	public int ChunkSize = 16;

	private static readonly Vector3I[] FaceDirs = new Vector3I[]
	{
		new Vector3I(0, 1, 0),   // HAUT (Y+)
		new Vector3I(0, -1, 0),  // BAS (Y-)
		new Vector3I(0, 0, -1),  // NORD (Z-)
		new Vector3I(0, 0, 1),   // SUD (Z+)
		new Vector3I(-1, 0, 0),  // OUEST (X-)
		new Vector3I(1, 0, 0)    // EST (X+)
	};

	private static readonly float[] FaceLights = new float[] { 1.0f, 0.5f, 0.8f, 0.8f, 0.6f, 0.6f };

	private static readonly Vector3[][] FaceVertices = new Vector3[][]
	{
		new Vector3[] { new Vector3(0, 1, 0), new Vector3(1, 1, 0), new Vector3(1, 1, 1), new Vector3(0, 1, 1) },
		new Vector3[] { new Vector3(0, 0, 1), new Vector3(1, 0, 1), new Vector3(1, 0, 0), new Vector3(0, 0, 0) },
		new Vector3[] { new Vector3(1, 1, 0), new Vector3(0, 1, 0), new Vector3(0, 0, 0), new Vector3(1, 0, 0) },
		new Vector3[] { new Vector3(0, 1, 1), new Vector3(1, 1, 1), new Vector3(1, 0, 1), new Vector3(0, 0, 1) },
		new Vector3[] { new Vector3(0, 1, 0), new Vector3(0, 1, 1), new Vector3(0, 0, 1), new Vector3(0, 0, 0) },
		new Vector3[] { new Vector3(1, 1, 1), new Vector3(1, 1, 0), new Vector3(1, 0, 0), new Vector3(1, 0, 1) }
	};

	public void InitChunk(Node level, Vector3I pos, int size, StandardMaterial3D sharedMaterial)
	{
		LevelNode = level;
		ChunkPos = pos;
		ChunkSize = size;
		Position = new Vector3(pos.X, pos.Y, pos.Z);
		MaterialOverride = sharedMaterial;
		
		CustomAabb = new Aabb(Vector3.Zero, new Vector3(size, size, size));

		// Couche fine matérielle : coupure GPU automatique à 3 chunks (48m)
		VisibilityRangeEnd = 112.0f;
		VisibilityRangeEndMargin = 16.0f;

		SetProcess(false);
		SetPhysicsProcess(false);
		SetProcessInput(false);
		SetProcessUnhandledInput(false);

		Visible = false;
	}

	public void SetBlockBuffer(byte[] blocks)
	{
		WorldBlocks = blocks;
	}

	public ChunkMeshData BuildMeshData(byte[] blocks, int worldWidth, int worldHeight, int worldDepth)
	{
		if (blocks == null) return default;

		int startX = ChunkPos.X;
		int startY = ChunkPos.Y;
		int startZ = ChunkPos.Z;

		// 1. Scan mémoire contiguë ultra-rapide
		bool hasBlocks = false;
		for (int y = 0; y < ChunkSize && !hasBlocks; y++)
		{
			int wy = startY + y;
			if (wy < 0 || wy >= worldHeight) continue;

			for (int z = 0; z < ChunkSize && !hasBlocks; z++)
			{
				int wz = startZ + z;
				if (wz < 0 || wz >= worldDepth) continue;

				int rowOffset = (wy * worldDepth + wz) * worldWidth;
				for (int x = 0; x < ChunkSize; x++)
				{
					int wx = startX + x;
					if (wx >= 0 && wx < worldWidth && blocks[rowOffset + wx] != 0)
					{
						hasBlocks = true;
						break;
					}
				}
			}
		}

		if (!hasBlocks)
			return default;

		// 2. Génération géométrique
		var vertices = new List<Vector3>();
		var uvs = new List<Vector2>();
		var colors = new List<Color>();

		float uvSize = 1.0f / 16.0f;

		for (int x = 0; x < ChunkSize; x++)
		{
			for (int y = 0; y < ChunkSize; y++)
			{
				for (int z = 0; z < ChunkSize; z++)
				{
					int wx = startX + x;
					int wy = startY + y;
					int wz = startZ + z;

					int id = GetTileRaw(blocks, wx, wy, wz, worldWidth, worldHeight, worldDepth);
					if (id == 0) continue;

					Vector3 blockPos = new Vector3(x, y, z);

					for (int f = 0; f < 6; f++)
					{
						Vector3I dir = FaceDirs[f];
						int neighborId = GetTileRaw(blocks, wx + dir.X, wy + dir.Y, wz + dir.Z, worldWidth, worldHeight, worldDepth);

						if (!IsOpaque(neighborId))
						{
							if (id == 18 && neighborId == 18) continue;

							int texIdx = GetTextureIndex(id, dir.Y);
							float u0 = (texIdx % 16) * uvSize;
							float v0 = (texIdx / 16) * uvSize;
							float u1 = u0 + uvSize;
							float v1 = v0 + uvSize;

							float l = FaceLights[f];
							Color c = new Color(l, l, l, 1.0f);

							Vector3 vTL = blockPos + FaceVertices[f][0];
							Vector3 vTR = blockPos + FaceVertices[f][1];
							Vector3 vBR = blockPos + FaceVertices[f][2];
							Vector3 vBL = blockPos + FaceVertices[f][3];

							// Triangle 1
							vertices.Add(vTL); uvs.Add(new Vector2(u0, v0)); colors.Add(c);
							vertices.Add(vTR); uvs.Add(new Vector2(u1, v0)); colors.Add(c);
							vertices.Add(vBR); uvs.Add(new Vector2(u1, v1)); colors.Add(c);

							// Triangle 2
							vertices.Add(vTL); uvs.Add(new Vector2(u0, v0)); colors.Add(c);
							vertices.Add(vBR); uvs.Add(new Vector2(u1, v1)); colors.Add(c);
							vertices.Add(vBL); uvs.Add(new Vector2(u0, v1)); colors.Add(c);
						}
					}
				}
			}
		}

		if (vertices.Count == 0)
			return default;

		return new ChunkMeshData
		{
			Vertices = vertices.ToArray(),
			UVs = uvs.ToArray(),
			Colors = colors.ToArray()
		};
	}

	public void ApplyMeshData(ChunkMeshData data, bool generateCollision = true)
	{
		if (!data.HasGeometry)
		{
			Mesh = null;
			Visible = false;
			UpdateCollision(null);
			return;
		}

		var arrays = new Godot.Collections.Array();
		arrays.Resize((int)Mesh.ArrayType.Max);
		arrays[(int)Mesh.ArrayType.Vertex] = data.Vertices;
		arrays[(int)Mesh.ArrayType.TexUV] = data.UVs;
		arrays[(int)Mesh.ArrayType.Color] = data.Colors;

		var arrMesh = new ArrayMesh();
		arrMesh.AddSurfaceFromArrays(Mesh.PrimitiveType.Triangles, arrays);
		Mesh = arrMesh;

		if (generateCollision)
		{
			UpdateCollision(arrMesh);
		}
	}

	public void RebuildAsync(bool generateCollision = true)
	{
		byte[] blocks = WorldBlocks;
		int w = (int)LevelNode.Get("width");
		int h = (int)LevelNode.Get("height");
		int d = (int)LevelNode.Get("depth");

		Task.Run(() =>
		{
			ChunkMeshData data = BuildMeshData(blocks, w, h, d);
			Callable.From(() =>
			{
				ApplyMeshData(data, generateCollision);
			}).CallDeferred();
		});
	}

	public void SetBlock(int x, int y, int z, int w, int d, byte type)
	{
		if (WorldBlocks != null)
		{
			int idx = (y * d + z) * w + x;
			if (idx >= 0 && idx < WorldBlocks.Length)
			{
				WorldBlocks[idx] = type;
			}
		}
	}

	public void Rebuild(bool generateCollision = true)
	{
		byte[] blocks = WorldBlocks;
		if (blocks == null)
		{
			blocks = (byte[])LevelNode.Get("blocks");
			WorldBlocks = blocks;
		}

		int w = (int)LevelNode.Get("width");
		int h = (int)LevelNode.Get("height");
		int d = (int)LevelNode.Get("depth");

		ChunkMeshData data = BuildMeshData(blocks, w, h, d);
		ApplyMeshData(data, generateCollision);
	}

	public void EnsureCollision()
	{
		if (Mesh is ArrayMesh arrMesh)
		{
			var colShape = FindChild("CollisionShape3D", true, false) as CollisionShape3D;
			if (colShape == null || colShape.Shape == null)
			{
				UpdateCollision(arrMesh);
			}
		}
	}

	private void UpdateCollision(ArrayMesh newMesh)
	{
		var colShape = FindChild("CollisionShape3D", true, false) as CollisionShape3D;
		if (newMesh == null)
		{
			if (colShape != null) colShape.Shape = null;
			return;
		}

		if (colShape != null)
		{
			colShape.Shape = newMesh.CreateTrimeshShape();
		}
		else
		{
			CreateTrimeshCollision();
		}
	}

	private static int GetTileRaw(byte[] blocks, int x, int y, int z, int w, int h, int d)
	{
		if (x < 0 || x >= w || y < 0 || y >= h || z < 0 || z >= d) return 0;
		return blocks[(y * d + z) * w + x];
	}

	private static bool IsOpaque(int id)
	{
		return id != 0 && id != 8 && id != 9 && id != 18;
	}

	private static int GetTextureIndex(int id, int faceY)
	{
		switch (id)
		{
			case 1: case 4: return 1;
			case 2:
				if (faceY > 0) return 0;
				if (faceY < 0) return 2;
				return 3;
			case 3: return 2;
			case 5: return 4;
			case 7: return 17;
			case 8: case 9: return 14;
			case 12: return 18;
			case 13: return 19;
			case 17: return faceY != 0 ? 21 : 20;
			case 18: return 22;
			default: return 1;
		}
	}
}
