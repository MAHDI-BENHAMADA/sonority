import 'package:flutter/material.dart';

class FloatingNotes extends StatefulWidget {
  final String initialNote;
  final Function(String) onNoteChanged;

  const FloatingNotes(
      {super.key, this.initialNote = '', required this.onNoteChanged});

  @override
  State<FloatingNotes> createState() => _FloatingNotesState();
}

class _FloatingNotesState extends State<FloatingNotes> {
  late TextEditingController _controller;
  bool _isExpanded = false;
  bool _isMinimized = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialNote);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Positioned(
      right: 16,
      top: MediaQuery.of(context).padding.top + 100,
      child: _isMinimized
          ? _buildMinimizedView()
          : _isExpanded
              ? _buildExpandedView()
              : _buildCollapsedView(),
    );
  }

  Widget _buildExpandedView() {
    return Container(
      width: 300,
      height: 300,
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.85),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withOpacity(0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              border: Border(
                  bottom: BorderSide(color: Colors.white.withOpacity(0.1))),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Notes',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Row(
                  children: [
                    IconButton(
                      icon: const Icon(Icons.minimize,
                          color: Colors.white, size: 20),
                      onPressed: () => setState(() => _isMinimized = true),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close,
                          color: Colors.white, size: 20),
                      onPressed: () => setState(() => _isExpanded = false),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: TextField(
                controller: _controller,
                onChanged: widget.onNoteChanged,
                maxLines: null,
                expands: true,
                style: const TextStyle(color: Colors.white, fontSize: 14),
                decoration: const InputDecoration(
                  border: InputBorder.none,
                  hintText:
                      '# Add your notes here...\n## Use markdown-style\n- Bullet points\n- Headers',
                  hintStyle: TextStyle(color: Colors.white54),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCollapsedView() {
    return GestureDetector(
      onTap: () => setState(() => _isExpanded = true),
      child: Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(
          color: Colors.black.withOpacity(0.7),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: Colors.white.withOpacity(0.5)),
        ),
        child: const Center(
          child: Icon(Icons.note_add, color: Colors.white),
        ),
      ),
    );
  }

  Widget _buildMinimizedView() {
    return GestureDetector(
      onTap: () => setState(() {
        _isMinimized = false;
        _isExpanded = true;
      }),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.black.withOpacity(0.7),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.white.withOpacity(0.3)),
        ),
        child: const Text(
          'Notes',
          style: TextStyle(color: Colors.white),
        ),
      ),
    );
  }
}
