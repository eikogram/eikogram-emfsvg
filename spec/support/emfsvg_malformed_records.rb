# frozen_string_literal: true

module Eikogram
  module Emfsvg
    module SpecSupport
      # Seeded structurally malformed EMF streams. A well-formed record stream
      # is built from Eikogram::Emf wire records, then one structural field is
      # corrupted on purpose: an object handle, a count or offset that
      # disagrees with the payload, a record nSize, a truncation point, or
      # records appended after EMR_EOF.
      class MalformedRecords
        KINDS = %i[bad_handle count_mismatch short_size truncate after_eof].freeze
        N_HANDLES = 8

        Record = Struct.new(:name, :bytes, :handles, :counts, keyword_init: true)

        def initialize(seed)
          @random = Random.new(seed)
          @kinds = []
          fixture = File.binread(File.expand_path("../fixtures/image1.emf", __dir__))
          @header = fixture.byteslice(0, fixture.unpack1("@4V")).freeze
          @records = RecordSet.new.build.freeze
        end

        attr_reader :records

        def base_bytes
          stream(@records)
        end

        # A stream of the given records, with the header counts patched.
        def stream(records)
          assemble(records.map(&:bytes))
        end

        def next_case
          # Shuffle in groups so even short runs exercise every corruption kind.
          @kinds = KINDS.shuffle(random: @random) if @kinds.empty?
          kind = @kinds.pop
          corruption = case kind
                       when :bad_handle then corrupt_bad_handle
                       when :count_mismatch then corrupt_count_mismatch
                       when :short_size then corrupt_short_size
                       when :truncate then corrupt_truncate
                       when :after_eof then corrupt_after_eof
                       end
          corruption.merge(kind: kind)
        end

        private

        def corrupt_bad_handle
          index, record = pick { |candidate| candidate.handles.any? }
          offset = record.handles.sample(random: @random)
          value = pick_value([0, N_HANDLES, N_HANDLES + 1, 0xFF, 0xFFFF, 0x7FFFFFFF, 0x80000000,
                              0x80000007, 0x80000013, 0x80000020, 0xFFFFFFFF, @random.rand(2**32)])
          patched(index, offset, value)
        end

        def corrupt_count_mismatch
          index, record = pick { |candidate| candidate.counts.any? }
          offset = record.counts.sample(random: @random)
          original = record.bytes.unpack1("@#{offset}V")
          value = pick_value([0, 1, original - 1, original + 1, (original * 2) + 7, record.bytes.bytesize,
                              0x7FFF, 0xFFFF, 0x7FFFFFFF, 0x80000000, 0xFFFFFFFF, @random.rand(2**32)])
          patched(index, offset, value & 0xFFFFFFFF)
        end

        def corrupt_short_size
          index, record = pick { |candidate| candidate.name != :eof }
          size = record.bytes.bytesize
          value = pick_value([0, 1, 4, 7, 8, size - 1, size - 2, size - 4, size + 4, @random.rand(size)])
          patched(index, 4, [value, 0].max)
        end

        def corrupt_truncate
          bytes = base_bytes
          offset = @random.rand(@header.bytesize...bytes.bytesize)
          { bytes: bytes.byteslice(0, offset), record: nil, offset: offset, value: nil }
        end

        def corrupt_after_eof
          extra = Array.new(@random.rand(1..4)) { @records[@random.rand(@records.length - 1)].bytes }
          extra << @random.bytes(@random.rand(1..16)) if @random.rand(2).zero?
          count_extra = @random.rand(2).zero?
          bytes = assemble(@records.map(&:bytes), extra: extra.join, count_extra: count_extra)
          { bytes: bytes, record: extra.length, offset: count_extra ? 1 : 0, value: nil }
        end

        def pick
          candidates = @records.each_with_index.select { |record, _| yield record }
          record, index = candidates.fetch(@random.rand(candidates.length))
          [index, record]
        end

        def pick_value(values)
          values.fetch(@random.rand(values.length))
        end

        def patched(index, offset, value)
          chunks = @records.map(&:bytes)
          chunk = chunks[index].dup
          chunk[offset, 4] = [value].pack("V")
          chunks[index] = chunk
          { bytes: assemble(chunks), record: @records[index].name, offset: offset, value: value }
        end

        def assemble(chunks, extra: "".b, count_extra: false)
          bytes = @header.b + chunks.join + extra
          records = chunks.length + 1 + (count_extra ? extra.bytesize.clamp(0, 1) : 0)
          bytes[48, 8] = [count_extra ? bytes.bytesize : bytes.bytesize - extra.bytesize, records].pack("V2")
          bytes[56, 2] = [N_HANDLES].pack("v")
          bytes
        end

        # Well-formed records; each lists the byte offsets of its handle and
        # count/offset fields so a case can corrupt exactly one of them.
        class RecordSet
          W = Eikogram::Emf::Emr::Binary::Records
          T = Eikogram::Emf::Emr::Binary::TypeCodes

          RECT = { left: 10, top: 10, right: 90, bottom: 60 }.freeze

          def build
            objects + drawing + bitmaps + teardown
          end

          private

          def objects
            [
              wire(:create_pen, W::CreatePen.new(i_type: T::CREATEPEN, ih_pen: 1, width: { x: 2 },
                                                 color: { red: 255 }),
                   handles: [8]),
              wire(:create_brush, W::CreateBrushIndirect.new(i_type: T::CREATEBRUSHINDIRECT, ih_brush: 2,
                                                             color: { green: 255 }), handles: [8]),
              select(1), select(2),
              wire(:create_font, W::CreateFontIndirectW.new(i_type: T::EXTCREATEFONTINDIRECTW, ih_object: 3,
                                                            body: logfont), handles: [8]),
              select(3),
              wire(:save_dc, W::SaveDc.new(i_type: T::SAVEDC)),
              wire(:set_world_transform, W::SetWorldTransform.new(i_type: T::SETWORLDTRANSFORM,
                                                                  xform: { m11: 1.0, m22: 1.0, dx: 5.0 }))
            ]
          end

          def drawing
            [
              wire(:move_to, W::MoveToEx.new(i_type: T::MOVETOEX, origin: { x: 10, y: 10 })),
              wire(:line_to, W::LineTo.new(i_type: T::LINETO, origin: { x: 90, y: 40 })),
              poly(:polyline16, W::Polyline16, T::POLYLINE16, 3),
              poly(:polygon16, W::Polygon16, T::POLYGON16, 4),
              poly(:polybezier16, W::PolyBezier16, T::POLYBEZIER16, 4),
              poly_polygon,
              poly_draw,
              wire(:begin_path, W::BeginPath.new(i_type: T::BEGINPATH)),
              wire(:path_move_to, W::MoveToEx.new(i_type: T::MOVETOEX, origin: { x: 20, y: 20 })),
              poly(:path_polyline16, W::Polyline16, T::POLYLINE16, 3),
              wire(:end_path, W::EndPath.new(i_type: T::ENDPATH)),
              wire(:stroke_path, W::StrokePath.new(i_type: T::STROKEPATH, rcl_bounds: RECT)),
              wire(:rectangle, W::Rectangle.new(i_type: T::RECTANGLE, rcl_box: RECT)),
              wire(:ellipse, W::Ellipse.new(i_type: T::ELLIPSE, rcl_box: RECT)),
              text
            ]
          end

          def bitmaps
            [
              clip_region,
              stretch_dibits,
              bit_blt,
              pattern_brush, select(4),
              ext_create_pen, select(5),
              wire(:rectangle, W::Rectangle.new(i_type: T::RECTANGLE, rcl_box: RECT))
            ]
          end

          def teardown
            [
              wire(:restore_dc, W::RestoreDc.new(i_type: T::RESTOREDC, saved_dc: -1), handles: [8]),
              *(1..5).map { |handle| delete(handle) },
              wire(:comment, W::Comment.new(i_type: T::COMMENT, cb_data: 4, data: "abcd"), counts: [8]),
              wire(:eof, W::Eof.new(i_type: T::EOF, n_size: 20, off_pal_entries: 16, n_size_last: 20))
            ]
          end

          def wire(name, record, handles: [], counts: [])
            record.n_size = record.num_bytes
            bytes = record.to_binary_s.b
            bytes << ("\0" * ((-bytes.bytesize) % 4))
            bytes[4, 4] = [bytes.bytesize].pack("V")
            Record.new(name: name, bytes: bytes.freeze, handles: handles, counts: counts)
          end

          # Records whose payloads are laid out by offsets are read back from
          # packed bytes, so Eikogram::Emf checks they are well formed.
          def read(name, klass, type, body, handles: [], counts: [])
            bytes = [type, body.bytesize + 8].pack("V2") + body
            wire(name, klass.read(bytes), handles: handles, counts: counts)
          end

          def select(handle)
            wire(:select_object, W::SelectObject.new(i_type: T::SELECTOBJECT, ih_object: handle), handles: [8])
          end

          def delete(handle)
            wire(:delete_object, W::DeleteObject.new(i_type: T::DELETEOBJECT, ih_object: handle), handles: [8])
          end

          def points(count)
            Array.new(count) { |index| { x: 10 + (index * 20), y: 10 + ((index % 2) * 30) } }
          end

          def poly(name, klass, type, count)
            wire(name, klass.new(i_type: type, rcl_bounds: RECT, cpts: count, apts: points(count)), counts: [24])
          end

          def poly_polygon
            wire(:polypolygon16, W::PolyPolygon16.new(i_type: T::POLYPOLYGON16, rcl_bounds: RECT, n_polys: 2,
                                                      c_pts_total: 6, a_poly_counts: [3, 3], apts: points(6)),
                 counts: [24, 28, 32, 36])
          end

          def poly_draw
            body = [10, 10, 90, 60, 3].pack("l<4V") + points(3).map { |p| [p[:x], p[:y]].pack("s<2") }.join +
                   [6, 2, 3].pack("C3")
            read(:polydraw16, W::PolyDraw16, T::POLYDRAW16, body.ljust((body.bytesize + 3) & ~3, "\0"), counts: [24])
          end

          def logfont
            [-12, 0, 0, 0, 400].pack("l<5") + [0, 0, 0, 0, 0, 0, 0, 0].pack("C8") +
              "Arial".encode("UTF-16LE").b.ljust(64, "\0")
          end

          def text
            string = "Hi".encode("UTF-16LE").b
            body = [10, 10, 90, 60, 1].pack("l<4V") + [1.0, 1.0].pack("e2") +
                   [10, 40, 2, 76, 0, 0, 0, 100, 100, 80].pack("l<2V3l<4V") + string + [8, 8].pack("V2")
            read(:ext_text_out_w, W::ExtTextOutW, T::EXTTEXTOUTW, body, counts: [44, 48, 72])
          end

          def clip_region
            rgn = [32, 1, 1, 16].pack("V4") + [0, 0, 50, 50].pack("l<4") + [0, 0, 50, 50].pack("l<4")
            read(:ext_select_clip_rgn, W::ExtSelectClipRgn, T::EXTSELECTCLIPRGN,
                 [rgn.bytesize, 5].pack("V2") + rgn, counts: [8, 12, 24, 28])
          end

          # A 2x2 32-bit BI_RGB DIB: 40-byte BITMAPINFOHEADER + 16 bytes of pixels.
          def dib
            [40, 2, 2, 1, 32, 0, 16, 0, 0, 0, 0].pack("Vl<2v2V6") + ([0x00FF8040].pack("V") * 4)
          end

          def stretch_dibits
            body = [10, 10, 50, 50, 10, 10, 0, 0, 2, 2, 80, 40, 120, 16, 0, 0x00CC0020, 40, 40]
                   .pack("l<4l<4l<2V4V2l<2") + dib
            read(:stretch_dibits, W::StretchDIBits, T::STRETCHDIBITS, body, counts: [48, 52, 56, 60, 40, 44])
          end

          def bit_blt
            body = [10, 10, 50, 50, 10, 10, 2, 2, 0x00CC0020, 0, 0].pack("l<4l<4Vl<2") +
                   [1.0, 0.0, 0.0, 1.0, 0.0, 0.0].pack("e6") + [0, 0, 100, 40, 140, 16].pack("V6") + dib
            read(:bit_blt, W::BitBlt, T::BITBLT, body, counts: [84, 88, 92, 96, 32, 36])
          end

          def pattern_brush
            body = [4, 0, 32, 40, 72, 16].pack("V6") + dib
            read(:create_dib_pattern_brush, W::CreateDibPatternBrushPt, T::CREATEDIBPATTERNBRUSHPT, body,
                 handles: [8], counts: [16, 20, 24, 28])
          end

          def ext_create_pen
            body = [5, 0, 0, 0, 0, 0x00010200, 3, 0, 0xFF0000, 0, 2].pack("V11") + [6, 3].pack("V2")
            read(:ext_create_pen, W::ExtCreatePen, T::EXTCREATEPEN, body, handles: [8], counts: [12, 16, 20, 24, 48])
          end
        end
      end
    end
  end
end
